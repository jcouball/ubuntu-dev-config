#!/bin/bash
#
# Certify the rebuild: run the README's "Rebuild from nothing" in a freshly
# installed Ubuntu Desktop that has never seen this repo, then verify the
# outcome with verify.sh.
#
# The fresh install is a virtual machine: a clone of the base image that
# prepare-base-vm.sh makes, which is the Ubuntu release rama runs, installed
# the way rama was. Runs on rama, as the user, with no sudo. It needs git, the
# QEMU packages from apt-packages.txt, membership of the kvm group, and the
# base image. Nothing here touches the machine it runs on apart from the VM's
# files in ~/.local/share/ubuntu-dev-config-cert and a log.
#
# Usage:
#   ./certification/certify.sh                  # certify main
#   ./certification/certify.sh --branch <name>  # certify a pushed branch, before it merges
#   ./certification/certify.sh --verify-only    # re-run the checks in the VM the last run
#                                               # left; reports the checks, never certifies
#   ./certification/certify.sh --inspect        # start the VM the last run left and
#                                               # open a shell in it
#   ./certification/certify.sh --no-replace     # stop if the VM the last run left is
#                                               # still there; do not delete it
#
# A named branch is strict, main included: the run stops unless this checkout
# is at the commit the branch has on GitHub. With no option the run builds main
# and only warns.
#
# The VM clones the repo from GitHub, so a branch has to be pushed. verify.sh
# comes from this checkout, so for a branch run the checkout has to be at the
# branch's commit. The transcripts go to certification/logs/, and the bootstrap
# log ends with the commit the VM built and the verdict.
#
# A run leaves its VM, shut down, whatever the verdict, so a failed machine can
# be looked at. The next full run deletes it and starts from the base image
# again. One run at a time: a second one, of any kind, stops while another is
# in progress.
#
# A CERTIFIED run is recorded afterwards with ./certification/record.sh, on
# rama.
#
# THE DEVIATIONS
#
# The point is to run what the README says, not a convenient variant, so every
# deviation is named. The first two are forced by nobody being at the machine:
#
#   1. The account.    The install made a user called certuser, not james,
#                      with an ssh server, a key this script logs in with, and
#                      passwordless sudo. The commands are run over ssh, with
#                      nobody signed in at the desktop, and not in a terminal
#                      there.
#   2. --promptString  Nobody is there to answer chezmoi's one question, so
#                      the host name is given up front.
#   3. --branch <name> In every run. The README's command clones stable, the
#                      branch that holds what has been certified. This clones
#                      what is about to be: main, or the branch named with
#                      --branch, so a change can be certified before it
#                      merges. Once a run is recorded, stable is moved to the
#                      commit it built, and the README's command then clones
#                      the same files.
#
# WHAT A PASS DOES NOT COVER
#
#   - The steps the README lists as done by hand afterwards: signing in to
#     Tailscale, 1Password and mail. verify.sh excludes the Tailscale sign-in
#     for the account certuser, and fails it for anyone else.
#   - What the desktop shows. The terminal font, the dock and the mouse are set
#     and read back as settings; nobody signs in to see them.
#   - Real hardware. The VM has QEMU's devices, not rama's.
#   - A restart. The machine is verified as the rebuild leaves it.
#
# THE VERDICT
#
# CERTIFIED needs both of: the last line verify.sh printed is its completion
# record and that record counts no failed check, and the commit the VM built is
# the one GitHub named before the VM started. The exit status of the bootstrap
# is reported and decides nothing: verify.sh runs whatever it was, because a
# script that exits 0 has proved nothing and a machine is judged by what is on
# it.

set -euo pipefail

REPO="${CERT_REPO:-jcouball/ubuntu-dev-config}"
HOST_NAME="${CERT_HOST_NAME:-rama}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="${LOG_DIR:-$SCRIPT_DIR/logs}"
# shellcheck source=/dev/null  # vm-lib.sh is checked as a file of its own.
. "$SCRIPT_DIR/vm-lib.sh"

RUN_SERIAL="$CERT_DIR/run-serial.log"

VERIFY_ONLY=0
INSPECT=0
NO_REPLACE=0
BRANCH=""
BRANCH_GIVEN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --verify-only) VERIFY_ONLY=1 ;;
    --inspect) INSPECT=1 ;;
    --no-replace) NO_REPLACE=1 ;;
    --branch)
      [ $# -ge 2 ] || { echo "--branch needs a branch name" >&2; exit 64; }
      BRANCH="$2"
      BRANCH_GIVEN=1
      shift
      ;;
    --help|-h)
      # The header comment: every line from the second up to the first that is
      # not a comment.
      awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 64 ;;
  esac
  shift
done

log()  { printf '\n\033[1m>> %s\033[0m\n' "$*" >&2; }
warn() { printf '\033[33m!! %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31m❌ %s\033[0m\n' "$*" >&2; exit 1; }

[ "$VERIFY_ONLY" -eq 0 ] || [ "$INSPECT" -eq 0 ] \
  || { echo "--verify-only and --inspect are two different runs." >&2; exit 64; }
if [ "$BRANCH_GIVEN" -eq 1 ] && { [ "$VERIFY_ONLY" -eq 1 ] || [ "$INSPECT" -eq 1 ]; }; then
  echo "--branch names what a full run builds. It means nothing with --verify-only or --inspect." >&2
  exit 64
fi

if [ "$NO_REPLACE" -eq 1 ] && { [ "$VERIFY_ONLY" -eq 1 ] || [ "$INSPECT" -eq 1 ]; }; then
  echo "--no-replace is about the VM a full run deletes. It means nothing with --verify-only or --inspect." >&2
  exit 64
fi

# The branch name is pasted into a command that runs in the VM, so only
# the characters a branch name can have are let in. The class is written out
# and the locale pinned so the test means the same under any bash and any
# locale. Checked whenever --branch was given: an empty name, as from an unset
# variable, must not be read as "no option" and certify main.
valid_branch_name() {
  local LC_ALL=C
  local pattern='^[A-Za-z0-9_][A-Za-z0-9_./-]*$'
  [[ "$1" =~ $pattern ]]
}

if [ "$BRANCH_GIVEN" -eq 1 ] && ! valid_branch_name "$BRANCH"; then
  echo "Not a branch name: '$BRANCH'" >&2
  exit 64
fi

# --branch main is a run of main: same clone command, same log file name.
# What it changes is the checkout check below, which a named branch makes
# strict. STRICT remembers that the branch was named.
STRICT="$BRANCH_GIVEN"
[ "$BRANCH" = "main" ] && BRANCH=""
TARGET_BRANCH="${BRANCH:-main}"
# A slash is the only character the pattern allows that a file name cannot hold.
LOG_SUFFIX="${BRANCH:+-${BRANCH//\//-}}"

# --- Preflight -------------------------------------------------------------

command -v git >/dev/null 2>&1 || die "git not found."
vm_preflight
[ -f "$BASE_DISK" ] && [ -f "$BASE_VARS" ] && [ -f "$BASE_INFO" ] \
  || die "There is no base image in $CERT_DIR. Make one: ./certification/prepare-base-vm.sh"
[ -f "$CERT_KEY" ] \
  || die "The certification key is missing: $CERT_KEY
     prepare-base-vm.sh makes it with the base image, which holds its public half."

# --no-replace: a full run deletes the VM the last run left. Asked for, the
# run stops while that VM's disk is there. The VM is shut down after every
# run, so its disk is the only sign that it exists. Asked twice: before the
# lock is opened, so that a refused run has touched nothing at all, and again
# under it, where no other run can be putting a disk there.
#
# The advice is to run again without the option, and not a command that
# deletes the files: the run deletes them under the lock, and a deletion by
# hand could take the disk from under a VM that --inspect has running.
refuse_to_replace() {
  [ "$NO_REPLACE" -eq 1 ] && [ -e "$RUN_DISK" ] || return 0
  die "The VM the last run left is still there, and --no-replace was given. Nothing was changed.
     Its disk: $RUN_DISK
     When that VM is no longer wanted, run again without --no-replace. That run deletes it."
}
refuse_to_replace

# One run at a time, and never while prepare-base-vm.sh is making a base
# image. --verify-only and --inspect take the lock too: checking or starting
# the VM while a full run is replacing it would check, or break, a machine
# that is half built.
vm_take_lock

REPO_URL="https://github.com/$REPO.git"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPECTED_COMMIT=""

if [ "$VERIFY_ONLY" -eq 0 ] && [ "$INSPECT" -eq 0 ]; then
  # --no-replace, asked again now that the lock is held.
  refuse_to_replace

  # What the VM is about to build, asked of GitHub before anything starts.
  #
  # The ref is spelled out in full, because a bare name given to ls-remote also
  # matches refs/heads/x/<name>. That is still not exact: ls-remote matches the
  # end of a ref, so refs/heads/<name> also returns a branch that is itself
  # named x/refs/heads/<name>, and lists it first. So the answer is filtered
  # for the one line whose ref is exactly the one asked for.
  log "Asking GitHub what $TARGET_BRANCH is in $REPO..."
  REMOTE_REFS="$(git ls-remote "$REPO_URL" "refs/heads/$TARGET_BRANCH")" \
    || die "Could not read the branches of $REPO_URL."
  # shellcheck disable=SC2016  # awk's $1 and $2 are awk's, not the shell's.
  EXPECTED_COMMIT="$(printf '%s\n' "$REMOTE_REFS" \
    | awk -v ref="refs/heads/$TARGET_BRANCH" '$2 == ref { print $1 }')"
  [ -n "$EXPECTED_COMMIT" ] \
    || die "Branch '$TARGET_BRANCH' is not on GitHub in $REPO. Push it first: the VM clones from GitHub."
  echo "   $TARGET_BRANCH is at $EXPECTED_COMMIT" >&2

  # The VM clones $REPO from GitHub, and verify.sh is copied in from
  # this checkout. If the two are at different revisions, one revision's files
  # are tested against another revision's checks. A run of a named branch
  # stops on that, main included. A run with no option builds main and only
  # warns, because the run of main that certifies a change
  # to these scripts is made from that change's branch, before it merges.
  LOCAL_HEAD="$(git -C "$REPO_ROOT" rev-parse HEAD)"
  VERIFY_CHANGES="$(git -C "$REPO_ROOT" status --porcelain -- certification/verify.sh)"
  if [ "$STRICT" -eq 1 ]; then
    # What to do about it. main takes changes only through a pull request, so
    # for main the advice is never to push: a change is certified from its own
    # branch.
    if [ -n "$BRANCH" ]; then
      HEAD_ADVICE="Check out '$BRANCH' and push or pull until they match."
      CHANGES_ADVICE="Commit and push it, or discard the changes."
    else
      HEAD_ADVICE="Check out main and pull, or certify the change from its own branch: --branch <branch>"
      CHANGES_ADVICE="Discard the changes, or commit them to a branch, push it, and certify that: --branch <branch>"
    fi
    [ "$LOCAL_HEAD" = "$EXPECTED_COMMIT" ] \
      || die "This checkout is at $LOCAL_HEAD, but '$TARGET_BRANCH' on GitHub is at $EXPECTED_COMMIT.
     verify.sh comes from this checkout, so the two have to be the same commit.
     $HEAD_ADVICE"
    [ -z "$VERIFY_CHANGES" ] \
      || die "certification/verify.sh has uncommitted changes.
     The VM would build '$TARGET_BRANCH' as pushed and be checked by a verify.sh
     that is in no commit. $CHANGES_ADVICE"
  else
    [ "$LOCAL_HEAD" = "$EXPECTED_COMMIT" ] \
      || warn "This checkout is at $LOCAL_HEAD, but main on GitHub is at $EXPECTED_COMMIT.
   The VM builds main; verify.sh comes from this checkout."
    [ -z "$VERIFY_CHANGES" ] \
      || warn "certification/verify.sh has uncommitted changes. The VM is checked by a verify.sh that is in no commit."
  fi
fi

# --- The VM ----------------------------------------------------------------

# Start the run's VM and wait until it answers ssh. Sets VM_PID.
start_vm() {
  [ -f "$RUN_DISK" ] && [ -f "$RUN_VARS" ] \
    || die "There is no VM from an earlier run in $CERT_DIR. Make one with a full run."
  # cache=unsafe: QEMU does not pass the guest's flushes on to rama's disk, so
  # installing packages does not wait for them. What a run writes can be lost
  # if rama stops while it is running, and that costs nothing: the next full
  # run starts from the base image again.
  vm_common_args "$RUN_DISK" "$RUN_VARS" ,cache=unsafe
  # -daemonize: QEMU goes on running when this script ends, which --inspect
  # needs while its shell is open and which leaves a machine to shut down
  # properly if this script is interrupted. 9>&-: QEMU must not inherit the
  # lock, or a VM that outlives this script would hold it and stop every
  # later run, the one that would clear it away included.
  qemu-system-x86_64 "${QEMU_ARGS[@]}" \
    -serial "file:$RUN_SERIAL" -pidfile "$RUN_PID_FILE" -daemonize 9>&- \
    || die "QEMU did not start."
  VM_PID="$(cat "$RUN_PID_FILE")"
  local status=0
  vm_wait_for_ssh 300 "$VM_PID" || status=$?
  if [ "$status" -ne 0 ]; then
    kill "$VM_PID" 2>/dev/null || true
    die "The VM did not answer ssh as $CERT_USER within 5 minutes. Its console is in $RUN_SERIAL"
  fi
}

# Run a command in the VM as the certification user. Stdin is closed to it: a
# command that reads stdin would otherwise eat this script's own.
in_guest() { vm_ssh "$1" </dev/null; }

# Copy a file into the VM. Over the ssh session, because the key is restricted
# and the rebuild turns forwarding off.
copy_to_guest() { vm_ssh "cat >'$2' && chmod 644 '$2'" <"$1"; }

# However this script ends, the VM is shut down and its disk is left. Set
# before anything starts a VM, --inspect included: bash runs this on SIGTERM
# and SIGHUP too, and a closed terminal is how an inspection is likely to end.
STARTED=0
# shellcheck disable=SC2329  # Called by the EXIT trap below.
cleanup() {
  if [ "$STARTED" -eq 1 ]; then vm_stop_run; fi
}
trap cleanup EXIT

if [ "$INSPECT" -eq 1 ]; then
  STARTED=1
  [ -n "$(vm_run_pid)" ] || { log "Starting the VM the last run left..."; start_vm; }
  log "A shell in the VM, as $CERT_USER. The VM is shut down when the shell ends."
  vm_ssh_options
  set +e
  ssh -t "${SSH_OPTIONS[@]}" "$CERT_USER@127.0.0.1"
  set -e
  log "Shutting the VM down..."
  vm_stop_run
  exit 0
fi

mkdir -p "$LOG_DIR"

# Bash counts SECONDS up by itself. The run's times are counted from here.
SECONDS=0

STAMP="$(date +%Y%m%d-%H%M%S)"
BOOTSTRAP_LOG="$LOG_DIR/bootstrap-$STAMP$LOG_SUFFIX.log"
VERIFY_LOG="$LOG_DIR/verify-$STAMP$LOG_SUFFIX.log"

# The verify.sh this run checks the VM with, copied now and kept beside the
# logs. The checks above describe the checkout as it is at this moment, and the
# VM is not verified until the bootstrap is over, a long time later. Copying
# verify.sh from the checkout then would use whatever is there by then: an
# edit, or another branch checked out in the meantime.
VERIFY_SNAPSHOT="$LOG_DIR/verify-$STAMP$LOG_SUFFIX.sh"
cp "$SCRIPT_DIR/verify.sh" "$VERIFY_SNAPSHOT" \
  || die "Could not copy verify.sh to $VERIFY_SNAPSHOT."

# A line for the terminal and for the bootstrap log.
note() { printf '%s\n' "$*" | tee -a "$BOOTSTRAP_LOG" >&2; }

# Put the time at the start of each line, as the line arrives. $1 names the
# step, for a first line that says when it began.
#
# The time is rama's, not the guest's, and is when the line arrived, not when
# its work began.
#
# The VERIFY-COMPLETE line is passed on as it is. It is a record for this script
# and record.sh to read, and both look for it at the start of a line.
#
# perl, as in mac-dev-config's certify.sh, which this is copied from. $| is set
# so that each line is written at once.
stamp() {
  # shellcheck disable=SC2016  # The variables are perl's.
  /usr/bin/perl -MPOSIX=strftime -e '
    $| = 1;
    sub now { strftime("%H:%M:%S", localtime) }
    print now(), " -- $ARGV[0] started\n";
    while (defined(my $line = <STDIN>)) {
      print now(), " " unless $line =~ /^VERIFY-COMPLETE /;
      print $line;
    }
  ' "$1"
}

# The run's time and each step's share of it, from the times in the bootstrap
# log. Arguments: the log, then in seconds the time before the bootstrap, the
# time verify.sh took, and the total.
#
# Each ">> " line a provisioning script prints starts a step, which lasts until
# the next one, so a new script needs nothing added here. What comes before the
# first is apt, chezmoi and the clone. Steps under 5 seconds are left to the
# last row, with the time between the parts of the run and the VM's shutdown.
#
# A script can name everything it is about to install and only then install it,
# as the one for the VS Code extensions does. Lines that arrive together and
# are the same up to a colon are one step, with the number of them. As separate
# steps, the last name would be given the time of them all.
#
# Every row is indented, so record.sh cannot take one for a line it looks for.
time_summary() {
  awk -v before="$2" -v verify="$3" -v total="$4" '
    function row(seconds, name) {
      printf "  %3d:%02d  %3d%%  %s\n", int(seconds / 60), seconds % 60, \
        (total > 0 ? 100 * seconds / total + 0.5 : 0), name
    }
    function finish(now) {
      if (step != "" && now - began >= 5) { row(now - began, step); listed += now - began }
    }
    BEGIN {
      print "== Time taken =="
      row(before, "Create and boot the VM")
      listed = before + verify
    }
    /^== What this run built ==$/ { exit }
    /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9] / {
      now = substr($0, 1, 2) * 3600 + substr($0, 4, 2) * 60 + substr($0, 7, 2) + days * 86400
      # Past midnight. A clock set back by a second or two is not that.
      if (now < last - 43200) { days++; now += 86400 }
      if (now < last) now = last
      last = now
      text = substr($0, 10)
      if (step == "") { step = "Install curl, git and chezmoi, clone the repo"; began = now }
      if (index(text, ">> ") == 1) {
        text = substr(text, 4)
        colon = index(text, ": ")
        kind = colon ? substr(text, 1, colon) : ""
        if (kind != "" && kind == last_kind && now - arrived <= 1) {
          step = kind " " (++count) " together"
        } else {
          finish(now); step = text; began = now; count = 1
        }
        last_kind = kind; arrived = now
      }
    }
    END {
      finish(last)
      row(verify, "Verify")
      row(total > listed ? total - listed : 0, "Everything else")
      row(total, "Total")
    }
  ' "$1"
}

VM_NAME="rama-cert-$STAMP"

if [ "$VERIFY_ONLY" -eq 1 ]; then
  log "Verifying the VM the last run left..."
  STARTED=1
  [ -n "$(vm_run_pid)" ] || start_vm
else
  log "Deleting the VM the last run left, and cloning the base image..."
  vm_stop_run
  rm -f "$RUN_DISK" "$RUN_VARS" "$RUN_SERIAL"
  # A clone is a new disk that holds only what differs from the base image, so
  # it is made in a moment and the base image is never written to.
  qemu-img create -q -f qcow2 -b "$BASE_DISK" -F qcow2 "$RUN_DISK" \
    || die "Could not clone $BASE_DISK."
  cp "$BASE_VARS" "$RUN_VARS"
  chmod 644 "$RUN_VARS"

  log "Starting the fresh VM, $VM_NAME..."
  STARTED=1
  start_vm
fi

# What the guest calls itself and what it runs, read from the guest.
GUEST_OS="$(in_guest 'sed -n "s/^PRETTY_NAME=//p" /etc/os-release' | tr -d '"' || true)"
GUEST_RELEASE="$(in_guest 'sed -n "s/^VERSION_ID=//p" /etc/os-release' | tr -d '"' || true)"
GUEST_ARCH="$(in_guest 'uname -m' || true)"
[ -n "$GUEST_RELEASE" ] || die "Could not read the VM's release from its /etc/os-release."

# Set when the commit the VM built is not known to be the one GitHub named.
COMMIT_PROBLEM=""
BUILT_COMMIT=""
BUILT_TREE=""

if [ "$VERIFY_ONLY" -eq 0 ]; then
  log "Bootstrap transcript: $BOOTSTRAP_LOG"
  note "== Certifying $REPO, branch $TARGET_BRANCH =="
  note "Expected commit: $EXPECTED_COMMIT"
  note "Base image:      $(tr '\n' ' ' <"$BASE_INFO" | sed 's/  */ /g; s/ $//')"
  note "Guest:           $GUEST_OS, $GUEST_ARCH, $VM_MEMORY_MB MB, $VM_CPUS CPUs"
  note "Host:            $(uname -s) $(uname -m)"
  note ""

  # --- Run the bootstrap ---------------------------------------------------

  # Always named, main included. The README's command names stable; left to
  # itself chezmoi would clone the repo's default branch, and the run would
  # depend on what that happens to be.
  BRANCH_OPTION="--branch $TARGET_BRANCH "

  # The two steps of "Rebuild from nothing", verbatim, plus deviations 2 and
  # 3. Do not "improve" them here -- the point is to test what the README says.
  #
  # Written to a file and run as a file. Piped to a shell, the first command
  # that read stdin would eat the rest of the script.
  BOOTSTRAP_FILE="$(mktemp)"
  # shellcheck disable=SC2016  # $(...) must stay unexpanded: it runs in the VM.
  printf '%s\n' 'set -e
# 1. What the next command needs.
sudo apt-get update && sudo apt-get install -y curl git

# 2. Everything else.
sudo -v && sh -c "$(curl -fsLS get.chezmoi.io)" -- -b /tmp/chezmoi-bootstrap \
  init --apply --promptString "Host name='"$HOST_NAME"'" '"$BRANCH_OPTION$REPO" >"$BOOTSTRAP_FILE"
  copy_to_guest "$BOOTSTRAP_FILE" /tmp/bootstrap.sh \
    || die "Could not copy the bootstrap commands into the VM."

  log "Running the bootstrap..."
  note "== The commands =="
  note "$(cat "$BOOTSTRAP_FILE")"
  note ""
  note "== The bootstrap =="
  rm -f "$BOOTSTRAP_FILE"

  # set +e: the pipeline is expected to fail when the bootstrap fails, and
  # with set -e plus pipefail that would end the script here, before the
  # machine is verified.
  BEFORE_BOOTSTRAP=$SECONDS
  set +e
  in_guest 'bash /tmp/bootstrap.sh' 2>&1 | stamp "Bootstrap" | tee -a "$BOOTSTRAP_LOG"
  INIT_STATUS=${PIPESTATUS[0]}
  set -e
  note "$(date +%H:%M:%S) -- Bootstrap ended, exit $INIT_STATUS"
  if [ "$INIT_STATUS" -eq 0 ]; then
    log "Bootstrap exited 0."
  else
    warn "Bootstrap exited $INIT_STATUS. Verifying anyway -- the exit code is not the point."
  fi

  # Name what was built. The commit GitHub gave before the start is only what
  # the VM was expected to clone: a push during the run changes what it gets,
  # and without this comparison that would show nowhere.
  BUILT="$(in_guest 'git -C ~/.local/share/chezmoi rev-parse HEAD "HEAD^{tree}"' 2>/dev/null || true)"
  BUILT_COMMIT="$(printf '%s\n' "$BUILT" | sed -n '1p')"
  BUILT_TREE="$(printf '%s\n' "$BUILT" | sed -n '2p')"
  SHA_PATTERN='^[0-9a-f]{40}$'

  note ""
  note "== What this run built =="
  note "Repo:         $REPO"
  note "Branch:       $TARGET_BRANCH"
  if [[ "$BUILT_COMMIT" =~ $SHA_PATTERN ]] && [[ "$BUILT_TREE" =~ $SHA_PATTERN ]]; then
    note "Commit:       $BUILT_COMMIT"
    note "Tree:         $BUILT_TREE"
    if [ "$BUILT_COMMIT" != "$EXPECTED_COMMIT" ]; then
      COMMIT_PROBLEM="The VM built $BUILT_COMMIT, but $TARGET_BRANCH was at $EXPECTED_COMMIT on GitHub when the run started. The branch moved during the run."
    fi
  else
    BUILT_COMMIT=""
    BUILT_TREE=""
    COMMIT_PROBLEM="The commit the VM built could not be read. The bootstrap may have failed before the clone."
  fi
  note "Architecture: $GUEST_ARCH"
  # What kind of clean machine this was, for record.sh to put in the tag, and
  # its release on a line of its own, which record.sh compares with rama's.
  note "Machine:      VM, $GUEST_OS, $GUEST_ARCH"
  note "Release:      $GUEST_RELEASE"
  note "Bootstrap:    exited $INIT_STATUS"
  [ -z "$COMMIT_PROBLEM" ] || note "$COMMIT_PROBLEM"
fi

# --- Verify ----------------------------------------------------------------

log "Verifying outcomes. Transcript: $VERIFY_LOG"

# The copy taken at the start, run in the VM as a file.
copy_to_guest "$VERIFY_SNAPSHOT" /tmp/verify.sh \
  || die "Could not copy verify.sh into the VM."

# set +e: the pipeline is expected to fail when verification fails.
BEFORE_VERIFY=$SECONDS
set +e
in_guest 'bash /tmp/verify.sh' 2>&1 | stamp "Verify" | tee "$VERIFY_LOG"
VERIFY_STATUS=${PIPESTATUS[0]}
set -e
VERIFY_SECONDS=$((SECONDS - BEFORE_VERIFY))

# Never trust a zero exit on its own. verify.sh prints its completion record as
# the last thing it does, so the last line of the log has to be that record,
# and the record has to say that nothing failed. A run that died partway has
# no record. A run cut off after the record but before its exit status was set
# has a record that says what failed. Neither may pass.
COMPLETE_LINE="$(tail -n 1 "$VERIFY_LOG")"
COMPLETE_ANY='^VERIFY-COMPLETE [0-9]+ passed [0-9]+ failed [0-9]+ warnings [0-9]+ excluded$'
COMPLETE_CLEAN='^VERIFY-COMPLETE [0-9]+ passed 0 failed [0-9]+ warnings [0-9]+ excluded$'
if ! [[ "$COMPLETE_LINE" =~ $COMPLETE_ANY ]]; then
  warn "verify.sh did not run to completion -- its result cannot be trusted."
  VERIFY_STATUS=1
elif ! [[ "$COMPLETE_LINE" =~ $COMPLETE_CLEAN ]]; then
  [ "$VERIFY_STATUS" -ne 0 ] \
    || warn "verify.sh exited 0, but its last line reports failures: $COMPLETE_LINE"
  VERIFY_STATUS=1
fi

# Passing every check certifies nothing if the commit that passed is unknown
# or is not the one this run set out to build.
if [ -n "$COMMIT_PROBLEM" ]; then
  VERIFY_STATUS=1
fi

# One status for every way of not passing. What is in VERIFY_STATUS until here
# is whatever the command that ran verify.sh exited with, and ssh exits 255
# when the connection drops, after the completion record as well as before it.
[ "$VERIFY_STATUS" -eq 0 ] || VERIFY_STATUS=1

log "Shutting the VM down. Its disk is left until the next full run."
vm_stop_run
STARTED=0

echo
if [ "$VERIFY_ONLY" -eq 1 ]; then
  # Never a certification. This run did not rebuild the VM, did not ask GitHub
  # for a commit and did not read the one the VM holds, so it cannot say what
  # passed the checks. A VM whose full run failed on its commit must not come
  # back CERTIFIED by being checked again.
  if [ "$VERIFY_STATUS" -eq 0 ]; then
    printf '\033[32m✅ CHECKS PASSED\033[0m -- NOT A CERTIFICATION: the VM was not rebuilt in this run.\n'
  else
    printf '\033[31m❌ CHECKS FAILED\033[0m -- see %s\n' "$VERIFY_LOG"
  fi
elif [ "$VERIFY_STATUS" -eq 0 ]; then
  printf '\033[32m✅ CERTIFIED\033[0m -- %s rebuilt from nothing and passed every check.\n' "$VM_NAME"
else
  printf '\033[31m❌ NOT CERTIFIED\033[0m -- see %s\n' "$VERIFY_LOG"
  [ -z "$COMMIT_PROBLEM" ] || printf '   %s\n' "$COMMIT_PROBLEM"
fi
if [ "$VERIFY_ONLY" -eq 0 ] && [ -n "$BUILT_COMMIT" ]; then
  printf '   Branch: %s\n   Commit: %s\n   Tree:   %s\n' "$TARGET_BRANCH" "$BUILT_COMMIT" "$BUILT_TREE"
fi

# Where the time went, on the terminal and in the bootstrap log. A summary that
# cannot be made does not change the verdict.
if [ "$VERIFY_ONLY" -eq 0 ]; then
  note ""
  note "$(time_summary "$BOOTSTRAP_LOG" "$BEFORE_BOOTSTRAP" "$VERIFY_SECONDS" "$SECONDS" || true)"
  note ""
fi

# The verdict and the name of the verify log, written to the end of the
# bootstrap log. record.sh reads them there: it tags a run only when this line
# says CERTIFIED, so it never has to work the verdict out again from the parts.
# A --verify-only run has no bootstrap log and is never a certification.
if [ "$VERIFY_ONLY" -eq 0 ]; then
  {
    printf 'Verify log: %s\n' "$(basename "$VERIFY_LOG")"
    if [ "$VERIFY_STATUS" -eq 0 ]; then
      printf 'Verdict: CERTIFIED\n'
    else
      printf 'Verdict: NOT CERTIFIED\n'
    fi
  } >>"$BOOTSTRAP_LOG"
fi

cat >&2 <<LEFT

The VM is shut down and left as it is until the next full run:

  ./certification/certify.sh --inspect       # start it and open a shell in it
  ./certification/certify.sh --verify-only   # re-check without rebuilding
LEFT

if [ "$VERIFY_ONLY" -eq 0 ] && [ "$VERIFY_STATUS" -eq 0 ]; then
  # The log's path as the shell has to be given it. The command below is there
  # to be pasted: printed as it is, a path with a space in it would arrive as
  # two arguments.
  LOG_ARGUMENT="$(printf '%q' "$BOOTSTRAP_LOG")"
  if [ -n "$BRANCH" ]; then
    cat >&2 <<NEXT

To record this certification: merge '$BRANCH', then on rama:

  cd "\$(chezmoi source-path)"
  sudo -v && chezmoi update
  ./certification/record.sh --log $LOG_ARGUMENT

--log, because record.sh runs in the chezmoi source and this run's logs are
here.
NEXT
  else
    cat >&2 <<NEXT

To record this certification, on rama:

  cd "\$(chezmoi source-path)"
  ./certification/record.sh --log $LOG_ARGUMENT
NEXT
  fi
fi

exit "$VERIFY_STATUS"
