#!/bin/bash
#
# What prepare-base-vm.sh and certify.sh share: where the certification VM's
# files are, and how QEMU is started and reached. Sourced, not run.
#
# The guest is on QEMU's user-mode network, which needs no root and no bridge.
# The network is given a subnet inside 192.168.0.0/16 on purpose: the rebuild
# turns the firewall on with ssh admitted from that range alone
# (ufw-rules.txt), and QEMU's default would present the host as 10.0.2.2. With
# this subnet the host arrives as 192.168.76.2, so the rule is exercised as
# rama has it and certify.sh can still log in afterwards.

# The scripts that source this file use the names set here, and the lint
# cannot see that from this file.
# shellcheck disable=SC2034

# One directory for everything that is not in the repo: the ISO, the base
# image, the clone a run makes, and the certification private key.
CERT_DIR="${CERT_DIR:-$HOME/.local/share/ubuntu-dev-config-cert}"
CERT_USER="${CERT_USER:-certuser}"
CERT_KEY="${CERT_KEY:-$CERT_DIR/id_ed25519_rama_certvm}"
CERT_SSH_PORT="${CERT_SSH_PORT:-2276}"

CERT_NET="192.168.76.0/24"
CERT_NET_HOST="192.168.76.2"

VM_MEMORY_MB="${CERT_VM_MEMORY_MB:-4096}"
VM_CPUS="${CERT_VM_CPUS:-8}"
VM_DISK_SIZE="${CERT_VM_DISK_SIZE:-40G}"

OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd

BASE_DISK="$CERT_DIR/base.qcow2"
BASE_VARS="$CERT_DIR/base-vars.fd"
BASE_INFO="$CERT_DIR/base.info"

# The VM a certification run makes: a clone of the base image, the clone's
# firmware settings, and the pid of the QEMU that runs it.
RUN_DISK="$CERT_DIR/run.qcow2"
RUN_VARS="$CERT_DIR/run-vars.fd"
RUN_PID_FILE="$CERT_DIR/run.pid"

CERT_LOCK="$CERT_DIR/run.lock"

# Take the one lock on $CERT_DIR, or stop. Everything that starts a VM or
# changes the files there holds it: the two share one ssh port, one base image
# and one set of file names. The lock is on file descriptor 9 and is held until
# the script exits. The kernel drops it then however the script ends, so a run
# that was killed leaves nothing to clear.
#
# A process the script starts inherits the descriptor and would go on holding
# the lock after the script has gone. So everything long-lived is started with
# `9>&-`: QEMU, and the server the installer reads its answers from.
vm_take_lock() {
  command -v flock >/dev/null 2>&1 || die "flock not found."
  exec 9>"$CERT_LOCK"
  flock -n 9 \
    || die "A certification run, or the making of a base image, is in progress on this machine. Wait for it to end."
}

# The pid of the VM a run left running, or nothing. The pid file alone is not
# believed: the process has to be a QEMU that was started from the run's disk.
vm_run_pid() {
  local pid=""
  [ -f "$RUN_PID_FILE" ] && pid="$(cat "$RUN_PID_FILE" 2>/dev/null || true)"
  if vm_is_running "$pid" "$RUN_DISK"; then
    printf '%s' "$pid"
  fi
}

# Shut a run's VM down from inside, and stop QEMU itself if that does not end
# it.
vm_stop_run() {
  local pid
  pid="$(vm_run_pid)"
  [ -n "$pid" ] || return 0
  vm_ssh 'sudo systemctl poweroff' </dev/null >/dev/null 2>&1 || true
  if ! vm_wait_for_exit "$pid" 120; then
    kill "$pid" 2>/dev/null || true
    vm_wait_for_exit "$pid" 15 || kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$RUN_PID_FILE"
}

# Stop unless this machine can run the VM. Needs die() from the caller.
vm_preflight() {
  local tool
  for tool in qemu-system-x86_64 qemu-img ssh; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found. The QEMU packages are in apt-packages.txt."
  done
  [ -f "$OVMF_CODE" ] && [ -f "$OVMF_VARS" ] \
    || die "The UEFI firmware is not at $OVMF_CODE. The ovmf package is in apt-packages.txt."
  [ -r /dev/kvm ] && [ -w /dev/kvm ] \
    || die "This login cannot open /dev/kvm.
     Script 01 adds the user to the kvm group, and that takes effect at the next
     login. 'id -nG' lists the groups this login has."
}

# Set QEMU_ARGS to the arguments every start of the VM has: the machine, the
# firmware, one disk and the network. $1 is the disk image and $2 its copy of
# the firmware's variable store, which holds the boot entry the installer
# wrote. $3, if given, is more options for the disk, each starting with a
# comma.
vm_common_args() {
  # The commas are QEMU's: each is inside one argument.
  # shellcheck disable=SC2054
  QEMU_ARGS=(
    -machine q35,accel=kvm
    -cpu host
    -m "$VM_MEMORY_MB"
    -smp "$VM_CPUS"
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
    -drive "if=pflash,format=raw,file=$2"
    -drive "if=virtio,format=qcow2,discard=unmap,file=$1${3:-}"
    -netdev "user,id=net0,net=$CERT_NET,hostfwd=tcp:127.0.0.1:$CERT_SSH_PORT-:22"
    -device virtio-net-pci,netdev=net0
    -device virtio-rng-pci
    -vga std
    -display none
  )
}

# The options every ssh to the guest has. Each clone is a new machine behind
# the same address and port, so its host key is neither checked nor kept.
vm_ssh_options() {
  SSH_OPTIONS=(
    -i "$CERT_KEY"
    -p "$CERT_SSH_PORT"
    -o IdentitiesOnly=yes
    -o BatchMode=yes
    -o StrictHostKeyChecking=no
    -o UserKnownHostsFile=/dev/null
    -o LogLevel=ERROR
    -o ConnectTimeout=5
    -o ControlMaster=no
    -o ControlPath=none
  )
}

# Run a command in the guest as the certification user.
vm_ssh() {
  vm_ssh_options
  # The command is meant to be handed to the guest's shell as the caller wrote
  # it.
  # shellcheck disable=SC2029
  ssh "${SSH_OPTIONS[@]}" "$CERT_USER@127.0.0.1" "$@"
}

# Wait until the guest answers ssh. $1 is how many seconds to wait and $2 the
# pid of the QEMU process, whose exit ends the wait at once.
vm_wait_for_ssh() {
  local deadline=$((SECONDS + $1))
  while [ "$SECONDS" -lt "$deadline" ]; do
    kill -0 "$2" 2>/dev/null || return 2
    if vm_ssh true </dev/null >/dev/null 2>&1; then
      return 0
    fi
    sleep 3
  done
  return 1
}

# Wait for the QEMU process $1 to exit, for up to $2 seconds.
vm_wait_for_exit() {
  local deadline=$((SECONDS + $2))
  while kill -0 "$1" 2>/dev/null; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 1
  done
  return 0
}

# Whether the process $1 is a QEMU this script's kind started from disk $2.
# Read from the process's own command line, so a pid that has been reused by
# something else is not mistaken for the VM.
vm_is_running() {
  [ -n "$1" ] && [ -r "/proc/$1/cmdline" ] || return 1
  # Read whole and then searched, never piped into grep -q: the scripts that
  # source this run under pipefail, where that can fail on a match.
  local command_line
  command_line="$(tr '\0' '\n' <"/proc/$1/cmdline" 2>/dev/null || true)"
  grep -qF -- "file=$2" <<<"$command_line"
}
