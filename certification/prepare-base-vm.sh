#!/bin/bash
#
# Make the certification base image: a freshly installed Ubuntu Desktop, of the
# release this machine runs, that certify.sh clones for every run.
#
# Runs on rama, as the user, with no sudo. It needs the QEMU packages from
# apt-packages.txt and membership of the kvm group, both of which the rebuild
# provides.
#
# Usage:
#   ./certification/prepare-base-vm.sh            # make the base image
#   ./certification/prepare-base-vm.sh --replace  # make it again over an existing one
#
# What it does:
#
#   1. Downloads the Ubuntu Desktop ISO for this machine's release, and checks
#      it against Ubuntu's signed checksum list. The ISO is kept for next time.
#   2. Makes the certification ssh key if there is none.
#   3. Installs Ubuntu from the ISO into a new disk image, unattended, as
#      autoinstall.yaml describes. This is the long part.
#   4. Boots a throwaway clone of the result and checks it: it answers ssh, it
#      is the release this machine runs, its root is ZFS, and `sudo -v` asks
#      for no password. The base image itself is never booted, so it stays a machine
#      nobody has logged in to.
#
# Make a new base image when rama moves to a new Ubuntu release. record.sh
# stops when the base image's release is not rama's.
#
# Everything is kept in one directory outside the repo,
# ~/.local/share/ubuntu-dev-config-cert: about 14 GB for the ISO and the base
# image, and about 12 GB more for the VM a certification run leaves.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null  # vm-lib.sh is checked as a file of its own.
. "$SCRIPT_DIR/vm-lib.sh"

SEED_PORT="${CERT_SEED_PORT:-8076}"
INSTALL_TIMEOUT="${CERT_INSTALL_TIMEOUT:-3600}"
MIRROR="${CERT_ISO_MIRROR:-https://releases.ubuntu.com}"
CDIMAGE_KEYRING=/usr/share/keyrings/ubuntu-cdimage-keyring.gpg

REPLACE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --replace) REPLACE=1 ;;
    --help|-h)
      awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 64 ;;
  esac
  shift
done

log()  { printf '\n\033[1m>> %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31m❌ %s\033[0m\n' "$*" >&2; exit 1; }

# A field of /etc/os-release.
os_field() { sed -n "s/^$1=//p" /etc/os-release | tr -d '"' | head -1; }

# --- Preflight -------------------------------------------------------------

vm_preflight
for tool in curl gpgv sha256sum xorriso ssh-keygen; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool not found."
done
[ -x /usr/bin/python3 ] || die "/usr/bin/python3 not found. It serves the autoinstall file to the installer."
[ -f "$CDIMAGE_KEYRING" ] || die "Ubuntu's CD image keyring is not at $CDIMAGE_KEYRING."
[ "$(os_field ID)" = "ubuntu" ] || die "This machine does not run Ubuntu, so there is no release to match."

RELEASE="$(os_field VERSION_ID)"
[ -n "$RELEASE" ] || die "Could not read this machine's release from /etc/os-release."

if [ -e "$BASE_DISK" ] && [ "$REPLACE" -eq 0 ]; then
  die "There is a base image already: $BASE_DISK
     $(tr '\n' ' ' <"$BASE_INFO" 2>/dev/null)
     To make it again, run this with --replace."
fi

mkdir -p "$CERT_DIR"
chmod 700 "$CERT_DIR"

# Before anything in $CERT_DIR is looked at or changed. A second run of this
# script would otherwise delete the first one's work directory under it.
vm_take_lock

# A VM a certification run left running holds the ssh port the check below
# needs, and its disk is about to lose its base image.
if [ -n "$(vm_run_pid)" ]; then
  log "Shutting down the VM the last certification run left..."
  vm_stop_run
fi

# Everything a run makes and does not keep.
WORK="$CERT_DIR/prepare.tmp"
# The pids of the processes this script starts and leaves running in the
# background: the seed server and the two QEMUs. One to a line.
WORK_PIDS="$WORK/pids"

# A run of this script that was killed outright (SIGKILL, or the machine's
# out-of-memory killer) ran no cleanup, so what it started may still be
# running: a QEMU writing to a disk in $WORK and holding the ssh port, and the
# seed server holding its port. They are stopped before $WORK is deleted under
# them. A pid in the file is believed only if the process's command line names
# a file in $WORK, which each of the three does, so a pid that has since been
# given to something else is left alone.
if [ -f "$WORK_PIDS" ]; then
  while read -r old_pid; do
    [[ "$old_pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$old_pid/cmdline" ] || continue
    old_command="$(tr '\0' '\n' <"/proc/$old_pid/cmdline" 2>/dev/null || true)"
    grep -qF -- "$WORK/" <<<"$old_command" || continue
    log "Stopping a process an earlier run of this script left: $old_pid"
    kill "$old_pid" 2>/dev/null || true
    vm_wait_for_exit "$old_pid" 15 || kill -9 "$old_pid" 2>/dev/null || true
  done <"$WORK_PIDS"
fi
rm -rf "$WORK"
mkdir "$WORK"

SEED_PID=""
QEMU_PID=""
# shellcheck disable=SC2329  # Called by the EXIT trap below.
cleanup() {
  if [ -n "$SEED_PID" ]; then kill "$SEED_PID" 2>/dev/null || true; fi
  if [ -n "$QEMU_PID" ]; then kill "$QEMU_PID" 2>/dev/null || true; fi
  # The serial log is the only record of an install that failed.
  if [ -f "$WORK/serial.log" ]; then
    mv -f "$WORK/serial.log" "$CERT_DIR/prepare-serial.log" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# --- The ISO ---------------------------------------------------------------

log "Finding the Ubuntu $RELEASE Desktop ISO..."

# The checksum list names the ISO, so the name is read from it and not built:
# a long-term release is published as 26.04.1, 26.04.2 and so on.
curl -fsSL -o "$WORK/SHA256SUMS" "$MIRROR/$RELEASE/SHA256SUMS" \
  || die "Could not download $MIRROR/$RELEASE/SHA256SUMS."
curl -fsSL -o "$WORK/SHA256SUMS.gpg" "$MIRROR/$RELEASE/SHA256SUMS.gpg" \
  || die "Could not download $MIRROR/$RELEASE/SHA256SUMS.gpg."
gpgv --keyring "$CDIMAGE_KEYRING" "$WORK/SHA256SUMS.gpg" "$WORK/SHA256SUMS" 2>"$WORK/gpgv.out" \
  || die "The checksum list is not signed by Ubuntu's CD image key:
$(cat "$WORK/gpgv.out")"

ISO_LINE="$(grep -E ' \*?ubuntu-[0-9.]+-desktop-amd64\.iso$' "$WORK/SHA256SUMS" | sort -k2 | tail -n 1)"
[ -n "$ISO_LINE" ] || die "The checksum list names no desktop ISO for amd64:
$(cat "$WORK/SHA256SUMS")"
ISO_SHA="${ISO_LINE%% *}"
ISO_NAME="${ISO_LINE##* }"
ISO_NAME="${ISO_NAME#\*}"
ISO="$CERT_DIR/$ISO_NAME"
echo "   $ISO_NAME" >&2

iso_is_good() { [ -f "$ISO" ] && [ "$(sha256sum "$ISO" | cut -d' ' -f1)" = "$ISO_SHA" ]; }

if iso_is_good; then
  echo "   Already downloaded, and its checksum matches." >&2
else
  log "Downloading it (about 6 GB)..."
  curl -fL --progress-bar -C - -o "$ISO" "$MIRROR/$RELEASE/$ISO_NAME" \
    || die "Could not download $MIRROR/$RELEASE/$ISO_NAME."
  iso_is_good || die "The downloaded ISO does not match its checksum. Delete $ISO and run this again."
  echo "   Its checksum matches." >&2
fi

# --- The key ---------------------------------------------------------------

# The key certify.sh logs in to the VM with. It has no passphrase, because
# nobody is there to type one, and it opens nothing but the VM: its public half
# is written for the account certuser alone, which rama does not have.
if [ -f "$CERT_KEY" ]; then
  log "The certification key is already there: $CERT_KEY"
else
  log "Making the certification key, $CERT_KEY..."
  ssh-keygen -q -t ed25519 -N '' -C "$(basename "$CERT_KEY")" -f "$CERT_KEY"
fi
[ -f "$CERT_KEY.pub" ] || die "The public half of the key is missing: $CERT_KEY.pub"
PUBLIC_KEY="$(cat "$CERT_KEY.pub")"

# --- The install -----------------------------------------------------------

log "Reading the installer's kernel out of the ISO..."
xorriso -osirrox on -indev "$ISO" \
  -extract /casper/vmlinuz "$WORK/vmlinuz" \
  -extract /casper/initrd "$WORK/initrd" >"$WORK/xorriso.out" 2>&1 \
  || die "Could not read /casper/vmlinuz and /casper/initrd out of the ISO:
$(tail -n 5 "$WORK/xorriso.out")"

# The installer fetches its instructions over http from this directory. The
# server listens on this machine alone, and the guest reaches it at the
# address QEMU gives the host.
mkdir "$WORK/seed"
sed -e "s|@PUBLIC_KEY@|$PUBLIC_KEY|" "$SCRIPT_DIR/autoinstall.yaml" >"$WORK/seed/user-data"
if grep -q '@[A-Z_]*@' "$WORK/seed/user-data"; then
  die "autoinstall.yaml has a value this script did not fill in."
fi
printf 'instance-id: certvm-base\n' >"$WORK/seed/meta-data"
: >"$WORK/seed/vendor-data"

/usr/bin/python3 -m http.server "$SEED_PORT" --bind 127.0.0.1 --directory "$WORK/seed" \
  >"$WORK/seed-server.log" 2>&1 9>&- &
SEED_PID=$!
echo "$SEED_PID" >>"$WORK_PIDS"
sleep 1
kill -0 "$SEED_PID" 2>/dev/null \
  || die "Could not serve the autoinstall file on port $SEED_PORT:
$(cat "$WORK/seed-server.log")"

NEW_DISK="$WORK/base.qcow2"
NEW_VARS="$WORK/base-vars.fd"
qemu-img create -q -f qcow2 "$NEW_DISK" "$VM_DISK_SIZE"
cp "$OVMF_VARS" "$NEW_VARS"

log "Installing Ubuntu $RELEASE Desktop, unattended. This takes a while..."
echo "   The installer's console is written to $WORK/serial.log" >&2

# `autoinstall` on the kernel command line is what lets the installer start
# without asking. The seed address ends in a slash: cloud-init adds the file
# names to it. -no-reboot makes QEMU exit when the installer powers off or
# restarts, which is how this script knows the install is over.
vm_common_args "$NEW_DISK" "$NEW_VARS"
timeout "$INSTALL_TIMEOUT" qemu-system-x86_64 "${QEMU_ARGS[@]}" \
  -cdrom "$ISO" \
  -kernel "$WORK/vmlinuz" \
  -initrd "$WORK/initrd" \
  -append "autoinstall ds=nocloud;s=http://$CERT_NET_HOST:$SEED_PORT/ console=tty0 console=ttyS0,115200 ---" \
  -serial "file:$WORK/serial.log" \
  -no-reboot 9>&- &
# The pid of `timeout`, which passes the signal it is sent on to QEMU.
QEMU_PID=$!
echo "$QEMU_PID" >>"$WORK_PIDS"
INSTALL_STATUS=0
wait "$QEMU_PID" || INSTALL_STATUS=$?
QEMU_PID=""
kill "$SEED_PID" 2>/dev/null || true
SEED_PID=""

if [ "$INSTALL_STATUS" -eq 124 ]; then
  die "The install did not finish in $INSTALL_TIMEOUT seconds. Its console is in $CERT_DIR/prepare-serial.log"
elif [ "$INSTALL_STATUS" -ne 0 ]; then
  die "QEMU exited $INSTALL_STATUS during the install. Its console is in $CERT_DIR/prepare-serial.log"
fi
grep -q 'GET /user-data' "$WORK/seed-server.log" \
  || die "The installer never asked for the autoinstall file, so it did not install unattended.
     Its console is in $CERT_DIR/prepare-serial.log"

# --- The check -------------------------------------------------------------

log "Booting a throwaway clone of the new image to check it..."

CHECK_DISK="$WORK/check.qcow2"
CHECK_VARS="$WORK/check-vars.fd"
qemu-img create -q -f qcow2 -b "$NEW_DISK" -F qcow2 "$CHECK_DISK"
cp "$NEW_VARS" "$CHECK_VARS"

vm_common_args "$CHECK_DISK" "$CHECK_VARS"
qemu-system-x86_64 "${QEMU_ARGS[@]}" -serial "file:$WORK/check-serial.log" 9>&- &
QEMU_PID=$!
echo "$QEMU_PID" >>"$WORK_PIDS"

WAIT_STATUS=0
vm_wait_for_ssh 300 "$QEMU_PID" || WAIT_STATUS=$?
[ "$WAIT_STATUS" -eq 0 ] \
  || die "The new image did not answer ssh as $CERT_USER within 5 minutes, so it is not kept.
$(tail -n 20 "$WORK/check-serial.log" 2>/dev/null)"

GUEST_RELEASE="$(vm_ssh 'sed -n "s/^VERSION_ID=//p" /etc/os-release' </dev/null | tr -d '"')"
GUEST_NAME="$(vm_ssh 'sed -n "s/^PRETTY_NAME=//p" /etc/os-release' </dev/null | tr -d '"')"
GUEST_ROOT="$(vm_ssh 'findmnt -no FSTYPE /' </dev/null)"
GUEST_MEMBERS="$(vm_ssh 'lsblk -rno FSTYPE' </dev/null | grep -c '^zfs_member$' || true)"

[ "$GUEST_RELEASE" = "$RELEASE" ] \
  || die "The new image runs Ubuntu '$GUEST_RELEASE', and this machine runs $RELEASE. It is not kept."
[ "$GUEST_ROOT" = "zfs" ] \
  || die "The new image's root is '$GUEST_ROOT', not zfs. It is not kept."
# `sudo -v` and not `sudo -n true`: the README's command starts with it, and it
# asks for a password when any rule that applies to the user does.
vm_ssh 'sudo -v' </dev/null \
  || die "'sudo -v' asks $CERT_USER for a password in the new image. It is not kept."
vm_ssh 'gsettings list-schemas | grep -qx org.gnome.shell' </dev/null \
  || die "GNOME Shell is not installed in the new image, so it is not a desktop. It is not kept."

echo "   $GUEST_NAME, root on zfs, $GUEST_MEMBERS ZFS pool member(s), sudo without a password." >&2

vm_ssh 'sudo systemctl poweroff' </dev/null >/dev/null 2>&1 || true
vm_wait_for_exit "$QEMU_PID" 120 || kill "$QEMU_PID" 2>/dev/null || true
QEMU_PID=""

# --- Keep it ---------------------------------------------------------------

# The disk the last certification run left is a clone of the old base image:
# it holds only what differs from it and reads the rest from $BASE_DISK by
# name. Over a new base image it would be a mix of two installs. So it goes
# first, and --verify-only and --inspect then say there is no VM until the
# next full run makes one.
if [ -e "$RUN_DISK" ] || [ -e "$RUN_VARS" ]; then
  echo "   Deleting the VM the last certification run left: it was a clone of the old base image." >&2
  rm -f "$RUN_DISK" "$RUN_VARS"
fi
mv -f "$NEW_DISK" "$BASE_DISK"
mv -f "$NEW_VARS" "$BASE_VARS"
chmod 444 "$BASE_DISK" "$BASE_VARS"
{
  echo "Release: $GUEST_RELEASE"
  echo "Name:    $GUEST_NAME"
  echo "ISO:     $ISO_NAME"
  echo "Made:    $(date +%Y-%m-%d)"
} >"$BASE_INFO"

log "The base image is ready: $BASE_DISK"
cat "$BASE_INFO" >&2
echo >&2
echo "The public half of the certification key, which private_authorized_keys.tmpl" >&2
echo "has to carry for the account $CERT_USER:" >&2
echo "   $PUBLIC_KEY" >&2
