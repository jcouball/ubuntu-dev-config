# ubuntu-dev-config

The configuration of `rama`, an x86_64 machine running Ubuntu 26.10 Desktop.
It is managed by [chezmoi](https://www.chezmoi.io/).

rama has two jobs:

- A backup development machine that can do most of what the Mac
  (`neuromancer`) does.
- A Linux test machine that other machines drive over ssh, the way `sophon` is
  used for Windows.

This repo is a sibling of
[mac-dev-config](https://github.com/jcouball/mac-dev-config) (macOS)
and [windows-dev-config](https://github.com/jcouball/windows-dev-config)
(Windows). Each repo configures one operating system, and this one currently
configures one machine, rama. Shared dotfiles are copied between the repos,
not templated, so a change to one operating system never needs testing on
another.

The three are worked on together in
[dev-config](https://github.com/jcouball/dev-config), the workspace they are
cloned into. Issues that span more than one of them are filed there.

**Status: applied to rama and verified there, rebuilt from nothing only in a
virtual machine.** The rebuild
procedure below runs to completion in a fresh install of Ubuntu 26.10 Desktop
in a VM on rama. [Re-certify the rebuild](#re-certify-the-rebuild) repeats that
test. See [Not done yet](#not-done-yet) for what it leaves untested.

## Contents

- **Do something**
  - [Install Ubuntu](#install-ubuntu): what to choose in the installer
  - [Rebuild from nothing](#rebuild-from-nothing): the emergency procedure
  - [Playbooks](#playbooks): everyday tasks
    - [Install a package or tool](#install-a-package-or-tool)
    - [Uninstall a package or tool](#uninstall-a-package-or-tool)
    - [Upgrade a language version](#upgrade-a-language-version)
    - [Install a Ruby for one test run](#install-a-ruby-for-one-test-run)
    - [Install a VS Code extension](#install-a-vs-code-extension)
    - [Change the dock](#change-the-dock)
    - [Add a dock icon for a web page](#add-a-dock-icon-for-a-web-page)
    - [Update everything](#update-everything)
    - [Find out what drifted](#find-out-what-drifted)
    - [Main and stable](#main-and-stable)
      - [The hooks](#the-hooks)
    - [Re-certify the rebuild](#re-certify-the-rebuild)
      - [Record a run and move stable](#record-a-run-and-move-stable)
      - [The certified run](#the-certified-run)
    - [The base image](#the-base-image)
- **Understand it**
  - [Principle: conventional Ubuntu](#principle-conventional-ubuntu)
  - [The stack](#the-stack): what installs what, and where it is declared
  - [Repository layout](#repository-layout): every file, and the scripts in
    the order chezmoi runs them
  - [Which shell](#which-shell)
  - [Remote access over SSH](#remote-access-over-ssh): key-only logins from the
    LAN and the tailnet
    - [The sudo rule for verify.sh](#the-sudo-rule-for-verifysh)
    - [Tailscale](#tailscale)
    - [Rex](#rex)
    - [Set up a client](#set-up-a-client)
    - [Connect from rama to another machine](#connect-from-rama-to-another-machine)
    - [Replace a key](#replace-a-key)
    - [Revoke a key](#revoke-a-key)
    - [Change the primary development machine](#change-the-primary-development-machine)
    - [Open a port](#open-a-port)
    - [Close a port](#close-a-port)
    - [Change sshd's settings](#change-sshds-settings)
  - [Deploy key](#deploy-key): how a push from an ssh session authenticates
  - [Updates](#updates): what upgrades what, and when
- **Why it is the way it is**
  - [Ownership decisions](#ownership-decisions)
  - [Static check](#static-check): what a pull request has to pass, and what
    that does not show
  - [Certification](#certification): why the rebuild is tested in a VM, and
    what a pass leaves untested
  - [Secrets](#secrets)
  - [Deliberately not managed](#deliberately-not-managed)
  - [Differences from mac-dev-config](#differences-from-mac-dev-config)
  - [Not done yet](#not-done-yet)

## Install Ubuntu

rama is a Dell Inspiron 3880 desktop with one 238 GB NVMe disk. Install from
the Ubuntu 26.10 Desktop ISO, with the network cable plugged in. The installer
shows these screens in this order; its wording changes between releases, so
match each by what it asks.

| Screen | Choice |
| --- | --- |
| Language | English |
| Accessibility | Nothing |
| Keyboard | English (US) |
| Network | The wired connection. Wi-Fi is not used |
| Try or install | Install Ubuntu |
| Interactive or automated | Interactive installation |
| Which apps to install | Default selection, the minimal desktop. Not the extended selection |
| Extra software | Leave both boxes unticked: third-party drivers, and support for more media formats |
| Disk setup | Erase the disk and install Ubuntu. Under the advanced features, ZFS, without encryption |
| Account | Name `James Couball`, computer name `rama`, username `james`, and a password required to log in |
| Time zone | `America/Los_Angeles` |

Why these:

- **26.10, not 26.04 LTS.** 26.10 is what the scripts have run on. It is an
  interim release. See [Updates](#updates) for when it has to be upgraded.
- **The minimal desktop and no extras.** The lists in this repo are the whole
  inventory of what is installed on top of Ubuntu. The Inspiron's Intel
  graphics needs no proprietary driver.
- **ZFS.** The installer labels it experimental. It puts the root pool,
  `rpool`, on the fourth partition, after the EFI, `/boot`, and swap
  partitions it creates. Script 08 exists because of this choice.
- **No encryption.** rama stays at home and has to come back from a reboot
  with nobody at the keyboard, so that other machines can drive it over ssh.
  Anyone who takes the disk can read it, including the `gh` and Claude Code
  sign-ins. The installer is the only place to change this.
- **The username `james`.** The ssh client entry under
  [Set up a client](#set-up-a-client) logs in as `james`.
- **The computer name `rama`.** chezmoi asks for the host name and offers the
  current one as the default, so naming the machine here makes that answer
  Enter.

## Rebuild from nothing

Run this on the fresh install, in a terminal on the desktop, because a fresh
install has no ssh server. The scripts that set the terminal font, the dock,
and the mouse need the user's session bus, which a terminal there has.

```bash
# 1. What the next command needs.
sudo apt-get update && sudo apt-get install -y curl git

# 2. Everything else.
sudo -v && sh -c "$(curl -fsLS get.chezmoi.io)" -- -b /tmp/chezmoi-bootstrap \
  init --apply --branch stable jcouball/ubuntu-dev-config
```

`stable` is the branch that holds the last certified commit;
[Main and stable](#main-and-stable) says how it moves.

Step 2 downloads a temporary copy of chezmoi and runs it. It asks what the
machine is called, then installs the apt packages, changes the login shell to
zsh, registers the vendor apt repositories, writes the config files, installs
the mise runtimes and tools, installs the VS Code extensions, installs any
snaps listed, restricts sshd to key logins, turns on the firewall, and sets up
the dock.

The temporary chezmoi in `/tmp` is only for this first run. mise installs the
permanent one.

Run `sudo -v` first and never `sudo chezmoi apply`, which would write
root-owned files into the home directory. The scripts call `sudo` themselves
where they need it.

If the apply stops because a download failed, run it again:
`sudo -v && chezmoi apply`. Every script is written to be run again, and a
download fails for reasons that have nothing to do with this repo: a 503 from
GitHub stopped a certification run on 2026-11-23, and the next run passed
unchanged.

Afterwards, by hand:

1. Give the machines that will drive rama the key. See
   [Set up a client](#set-up-a-client).
2. Sign in to Tailscale, so rama can be reached from outside the LAN. See
   [Tailscale](#tailscale).
3. Log out and back in so the login shell change and the `docker` and `kvm`
   group memberships take effect.
4. Log into 1Password.
5. Sign in to mail in Thunderbird, and set View > Layout to Classic View.
6. Run `claude` to sign in. Run `gh auth login` only if rama is the primary
   development machine. See
   [Change the primary development machine](#change-the-primary-development-machine).
7. Sign in to VS Code with GitHub and turn on Settings Sync.
8. Sign in to Telegram by scanning its QR code from the phone app.

The rebuilt machine's chezmoi source is on `stable`, because that is what the
command above cloned. Leave it there until the configuration is next changed
on rama, or a certification is to be run. Then put the source on `main`, which
is where rama's source normally is:

```bash
chezmoi git -- fetch origin && chezmoi git -- switch main && sudo -v && chezmoi update
```

[Main and stable](#main-and-stable) says why.

## Playbooks

### Install a package or tool

Check the sources in order:

1. `apt-cache policy name`. If Ubuntu has a usable version, add the name to
   `apt-packages.txt`.
2. If the vendor publishes an apt repository, add an `add_repository` line and
   the package name to script 03.
3. Otherwise add it to `dot_config/mise/config.toml`. `mise registry | grep
   name` shows whether mise knows it.
4. For a GUI application that none of those has, add it to
   `snap-packages.txt`. `snap info name` shows who publishes the snap.

Then `chezmoi apply`.

### Uninstall a package or tool

Delete the line that installs it, then uninstall by hand (`sudo apt-get remove
name`, `mise uninstall name`, or `sudo snap remove name`). No script
uninstalls.

### Upgrade a language version

Edit the version in `dot_config/mise/config.toml`, then `chezmoi apply`.

`mise outdated --bump` lists the newer release of each runtime. `--bump` is
required: every runtime is pinned to an exact version, and without the flag
`mise outdated` looks only within the pin and lists none of them.

The mise commands themselves, with what each option is for, are in the
[mise cheat sheet](https://github.com/jcouball/dev-config/blob/main/mise.md), which every
machine shares.

### Install a Ruby for one test run

To test on a Ruby that is not installed, run `mise install ruby@3.3`. It
installs beside the others and changes no default. topgrade leaves it
installed. Remove it with `mise uninstall ruby@<version>`. A `mise prune` run
by hand removes it too: see the note under [Updates](#updates).

### Install a VS Code extension

Add its id to `vscode-extensions.txt`, then `chezmoi apply`.

Settings Sync is on as well and carries extensions, so one installed on another
machine appears here before the file lists it. Add the line anyway:
`verify.sh` warns about an installed extension the file does not list.

To remove an extension, delete its line and run
`code --uninstall-extension <publisher.name>`. If the line stays, script 05
installs the extension again the next time the file changes, and Settings Sync
carries it back to the other machines.

### Change the dock

Pin, unpin, or reorder in the dock itself, and change its settings in
Settings > Ubuntu Desktop > Dock. Then run `dock-capture`, which rewrites
`dock-favorites.txt` and `dock-settings.txt` from the live dock, and
commit. `chezmoi status` does not report a dock changed by hand, and the next
apply that runs script 11 puts the dock back the way the lists have it.
Editing the lists and running `chezmoi apply` works too.

### Add a dock icon for a web page

Copy `dot_local/share/private_applications/glinet.desktop` under a new name and
change `Name`, the URL in `Exec`, `Icon`, and `StartupWMClass`. Put a PNG icon
named after the `Icon` value in `dot_local/share/icons/hicolor/SIZE/apps/`,
where `SIZE` is the image's size, such as `256x256`. Add the launcher's file
name to `dock-favorites.txt`, then `chezmoi apply`.

### Update everything

Run `topgrade`. See [Updates](#updates).

### Find out what drifted

Two commands compare the files chezmoi manages with the repo:

```bash
chezmoi status
chezmoi diff
```

`verify.sh` is the stronger check, because it looks at outcomes, not files.
On rama, in the chezmoi source:

```bash
./certification/verify.sh
```

It asks for no password and needs no terminal. sshd's effective settings and
the firewall's rules can only be read as root, and
[the sudo rule for verify.sh](#the-sudo-rule-for-verifysh) allows exactly
those reads. Where the rule is missing, run `sudo -v` first; without either,
those checks print `WARN` and the rest run. Nothing is skipped on rama, so a
clean run ends with 0 warnings and 0 excluded.

What `verify.sh` expects comes from the chezmoi source directory on the machine
it runs on: the package lists, the firewall rules, the dock, the sshd settings.
So a machine is checked against the commit it was built from, and those files
are not repeated in the script.

Each check prints one line: `PASS`, `FAIL`, `WARN` or `SKIP`. `WARN` means
something unexpected that is worth a look. `SKIP` means the machine cannot have
the thing at all, as the certification VM cannot be signed in to Tailscale.
The last line is `VERIFY-COMPLETE` with the four counts, and the exit status
is 1 if any check failed.

### Main and stable

A change merges to `main`. A rebuild clones `stable`. Between the two is a
certification.

| Branch | Holds | Moved by |
| --- | --- | --- |
| `main` | every merged change, certified or not | a pull request |
| `stable` | the last commit that was certified | `certification/record.sh`, and nothing else |

`main` is often ahead of `stable`, and that is the normal state, not a fault,
because several changes can merge and be certified together.

```bash
git fetch origin
git log --oneline origin/stable..origin/main    # merged, not yet certified
```

rama's own chezmoi source follows `main`, not `stable`. It is the one machine
this repo configures, so it is where the configuration is changed. The second
half of a certification is `verify.sh` passing on it, so it has to take a
commit before the commit can be certified. `stable` is for
[Rebuild from nothing](#rebuild-from-nothing).

A rama that has just been rebuilt is the exception. Its source is on `stable`,
which is what the rebuild cloned. `chezmoi update` there keeps following
`stable`, and `record.sh` stops on a source that follows `stable` and says so.
Put the source on `main` before certifying or changing anything:

```bash
chezmoi git -- fetch origin && chezmoi git -- switch main && sudo -v && chezmoi update
```

A ruleset stops `stable` being deleted or moved backwards. Nothing on GitHub
can check that a commit pushed to it was certified. `record.sh` is what keeps
that true. It moves `stable` only to a commit it has just tagged, in the same
push as the tag.

mac-dev-config has two machines and so two roles, one following `stable`. Its
README describes them.

#### The hooks

That leaves one accident GitHub accepts: a commit made in a source that has
`stable` checked out, as a rama that has just been rebuilt does, and then
pushed. Two git hooks in `.githooks/` stop it in the clone. They are the same
two as in mac-dev-config:

| Hook | Stops | Lets through |
| --- | --- | --- |
| `pre-commit` | a commit while `main` or `stable` is checked out | any other branch, and a detached `HEAD`, which is what a rebase commits with |
| `pre-push` | a push to `stable`, from any local branch, of a commit with no `certified/` tag | a commit that has the tag in this clone or gets it in the same push, which is what `record.sh` pushes |

git runs a versioned hook only in a clone whose `core.hooksPath` names the
directory. Script 13 sets that in the chezmoi source on every apply, and
`verify.sh` checks it. `clone-repos.sh` in
[dev-config](https://github.com/jcouball/dev-config) sets it in a working
clone. In any other clone:

```bash
git config core.hooksPath .githooks
```

The hooks are a guard against accidents, not a control. Each lives in one
clone, and `--no-verify` skips it. The rulesets are the control.

### Re-certify the rebuild

```bash
./certification/certify.sh                  # certify main
./certification/certify.sh --branch <name>  # try a branch before it merges
./certification/certify.sh --verify-only    # re-run the checks in the VM the last run left
./certification/certify.sh --inspect        # start that VM and open a shell in it
./certification/certify.sh --no-replace     # stop if that VM is still there
```

The three config repos' certification scripts take the same options, print the
same check lines and verdicts, and make the same tag.
[The certification script interface](https://github.com/jcouball/dev-config/blob/main/certification-interface.md)
says what they share, and where this repo differs: `--inspect` is its own.

It needs git, QEMU, the `kvm` group and the base image on rama, and changes
nothing there apart from the VM's files and the logs. It can be run over ssh.

A pull request does not need a certification run to merge. It needs review, and
whatever shows the change itself works: a script run against stand-ins, a test
of the logic, an apply in a scratch directory. The pull request says what was
done.

Certify `main` when there is something on it that a rebuild should get. On
rama, in the chezmoi source, with `main` applied there first:

```bash
cd "$(chezmoi source-path)"
sudo -v && chezmoi update
./certification/certify.sh
```

That assumes the source follows `main`. On a rama that has just been rebuilt it
follows `stable`. See [Main and stable](#main-and-stable). A run takes about
four minutes on rama.

**What needs a run before it reaches `stable`:** anything a rebuild runs or
reads. That is a script under `.chezmoiscripts`, one of the package lists,
`.chezmoi.toml.tmpl`, `.chezmoiignore`, a managed config file, and `verify.sh`.
A tightened check counts exactly as a changed script does, because the previous
run passed a test that no longer exists.

**What does not:** the README, `CLAUDE.md`, `record.sh` and the files under
`.github`. A commit that
changes only those can sit on `main` until the next run takes it along.
`certify.sh`, `prepare-base-vm.sh` and `autoinstall.yaml` are tested by the
next run they make.

**One run can cover several changes.** It certifies the tip of `main`, and
everything merged since the last tag is in that commit. When a run of several
changes fails, the logs usually name the script. If they do not, certify the
changes one at a time with `--branch`.

**To try one change in a VM before it merges**, name its branch. This is worth
the wait for any change to a script under `.chezmoiscripts` or to a package
list, because a clean machine finds what nothing else does, and a test of one
part of the rebuild says nothing about the order of the whole. Run it once,
after review, on the commit that will merge. A new commit on the branch means
a new run. Because the checkout has to be at the branch's commit, make the run
from a scratch clone on rama, not from the chezmoi source.

The VM clones the repo from GitHub, as the README's command does, and
`verify.sh` comes from the local checkout, copied at the start of the run. So
for a branch the script stops before starting a VM unless all three of these
hold:

- the branch is pushed,
- the local checkout is at the commit the branch has on GitHub, and
- `certification/verify.sh` has no uncommitted changes.

`--branch main` is held to the same three. A run with no option also builds
`main`, and only warns when the checkout is at another commit or `verify.sh`
has uncommitted changes. When `--branch main` stops, nothing is pushed to
`main` to make it pass: check out `main` and pull, or certify the change from
its own branch.

The transcripts go to `certification/logs/`, which git ignores:
`bootstrap-<stamp>[-<branch>].log`, `verify-<stamp>[-<branch>].log`, and the
copy of `verify.sh` that produced the second. The bootstrap log ends with the
commit and the tree the VM built, what the VM ran, and the verdict. For a
branch run made before a merge, put the commit, the tree and the verdict in
the pull request.

Each line of output in a transcript starts with the time it arrived. The run
ends with a table of the time each step took and its share of the total, which
is in the bootstrap log too.

**The verdict.** CERTIFIED needs both of:

- the last line `verify.sh` printed is its `VERIFY-COMPLETE` record, and the
  record counts no failed check, and
- the commit the VM built is the one GitHub named before the run started.

The exit status of the bootstrap is reported and decides nothing. `verify.sh`
runs whatever it was, because a script that exits 0 has proved nothing.

**One run at a time.** A run holds a lock until it ends, and a second run of
any kind stops while it is held. `prepare-base-vm.sh` holds the same lock, so
a base image is never made or replaced under a run.

**The VM is left, shut down.** A run ends by shutting its VM down, whatever
the verdict, so the guest's memory goes back to rama. Its disk stays
until the next full run, which deletes it and clones the base image again. To
look at a machine that failed, `--inspect` starts it, opens a shell in it as
`certuser`, and shuts it down when the shell ends.

To keep that VM from being deleted, add `--no-replace` to a full run. The run
then stops while the VM's disk is there, and changes nothing. When the VM is
no longer wanted, run again without `--no-replace`. Do not delete the disk by
hand: the run deletes it under the lock, and a VM that `--inspect` has running
is using it.

`--verify-only` never certifies. It starts the VM the last run left, re-runs
the checks in it, and says whether they passed. It did not rebuild the VM and
does not know which commit it holds, so its result is for looking into a
failure. It cannot be recorded.

[What certification cannot cover](#what-certification-cannot-cover) lists
what a pass leaves untested.

The script's header names each place it departs from the README's procedure:
the account is `certuser`, and the commands are run over ssh with nobody signed
in at the desktop; it answers the host name question with `--promptString`;
and it always names the branch it clones, `main` or the one given with
`--branch`, where the README's command names `stable`.

#### Record a run and move stable

A run gives the clean-machine result only. To record it, on rama, in the
chezmoi source:

```bash
cd "$(chezmoi source-path)"
sudo -v && chezmoi update       # after the merge, for a branch run
./certification/record.sh       # --dry-run shows the tag and makes nothing
```

`record.sh` reads the logs beside it, which is right for a run of `main` made
in the chezmoi source. A branch run is made in a scratch clone, and its logs
are there. Give that run's bootstrap log, as the end of the run prints it:

```bash
./certification/record.sh --log ~/<scratch clone>/certification/logs/bootstrap-<stamp>-<branch>.log
```

The verify log and the copy of `verify.sh` are found beside the log named.

`record.sh` reads the clean-machine result from the run's logs, then stops
unless all of these hold:

- this machine is rama,
- the run was CERTIFIED,
- the commit to certify is on `main` and has no `certified/` tag yet,
- `stable` is a commit of `main`,
- the clean machine ran the Ubuntu release rama runs,
- its tree is the tree the clean machine built,
- the `verify.sh` that checked the clean machine is the one at that commit,
- the chezmoi source on rama is at that commit, with nothing uncommitted, both
  before `verify.sh` runs and after it,
- the tag and `stable` can be pushed from this session, and
- `verify.sh` passes on rama with 0 warnings and 0 excluded, which is the
  real-hardware half. A warning or an excluded check there is a check that was
  not made.

It asks for no password and needs no terminal: `verify.sh` reads sshd's
settings and the firewall's rules as root through
[the sudo rule for verify.sh](#the-sudo-rule-for-verifysh). If the rule is not
answering, it says so and asks for the password as it used to, which needs a
terminal.

`chezmoi update` is different. It asks for the password whenever a script that
needs root runs, so after a merge that changes one, the update is the owner's
to run.

It then shows the tag, creates it on the commit, and pushes the tag and
`stable` together, so both arrive or neither does. The push uses the
[deploy key](#deploy-key). It certifies the tip of `main` unless `--commit`
names another commit, and reads the newest full run unless `--log` names
another bootstrap log. An older commit recorded with `--commit` gets its tag
and leaves `stable` where it is. If the trees differ, certify `main` and
record that run.

Nothing is committed, so no pull request is needed to record a certification.

#### The certified run

Each certification is an annotated tag on the commit it certifies, named
`certified/<date>-<short commit>`. The tag's message holds the result:

```bash
git fetch --tags
git tag -l 'certified/*' --sort=-creatordate | head -1    # the latest
git tag -n99 -l 'certified/*'                             # all of them, with results
```

```text
Certified 1a2b3c4 on 2026-11-24

Clean-machine result: 72 passed, 0 failed, 0 warnings, 1 excluded
Real-hardware result: 73 passed, 0 failed, 0 warnings, 0 excluded

Machine:      VM, Ubuntu 26.10, x86_64
Host:         rama, Ubuntu 26.10
Built from:   main
Tree:         <the tree of the commit>
```

A tag that exists always means both halves: the rebuild in a clean machine,
and `verify.sh` on rama with the same commit applied. `Machine` says what the
clean machine was, and `Host` what rama runs. `record.sh` stops unless the two
are the same release. A tag from before 2026-12 names a container on its
`Machine` line. Those runs could not check systemd, udev, the firewall, the
snaps or the desktop settings, which were checked on rama alone.

What changed between two certifications is in the commits between their tags:
`git log <older tag>..<newer tag>`. A tag has one more line, `Triggered by:`,
when `record.sh` was given `--reason "<one line>"`. That is for a trigger no
commit records: an Ubuntu upgrade, a new image, or a second run of a commit
that has not changed.

The tags are not signed. A ruleset on `certified/*` stops one being deleted or
moved, so a record cannot change after it is made. To correct a wrong tag,
turn the ruleset off first, on purpose.

### The base image

The base image is the machine every run starts from. It is Ubuntu Desktop, of
the release rama runs, as its installer leaves it. Make it once, and again
when rama moves to a new release:

```bash
./certification/prepare-base-vm.sh            # make it
./certification/prepare-base-vm.sh --replace  # make it again
```

It needs no sudo. It needs the QEMU packages and membership of the `kvm`
group, which the rebuild provides, and a login made since that membership was
added. It takes about 16 minutes on rama, after a download of about 6 GB the
first time.

The script:

1. Downloads the Ubuntu Desktop ISO for the release in rama's
   `/etc/os-release`, and checks it against Ubuntu's checksum list, whose
   signature it checks first. The ISO is kept.
2. Makes the certification ssh key if there is none.
3. Installs Ubuntu from the ISO into a new disk image, unattended, as
   [certification/autoinstall.yaml](certification/autoinstall.yaml) says.
4. Boots a throwaway clone of the result and checks it: it answers ssh, it is
   the release rama runs, its root is ZFS, and `sudo -v` asks for no password.
   Only then is the image kept. The base image itself is never booted.
5. With `--replace`, deletes the VM the last run left as it puts the new
   image in place. That VM's disk is a clone of the old image and is no use
   over another one. `--verify-only` and `--inspect` have nothing to start
   until the next full run.

The install asks for what [Install Ubuntu](#install-ubuntu) says to choose by
hand: the minimal desktop, no extra software, and ZFS without encryption. The
VM has rama's layout: an EFI partition, `/boot`, swap, and `rpool`. What it
adds is there so that a script can drive the machine with nobody at it, and is
no part of the rebuild:

- **The account is `certuser`, not `james`.** A defect that only shows for a
  user who is not the owner shows here.
- **An ssh server and the certification key.** A fresh install has neither.
- **`sudo` asks `certuser` for no password.** The account is not in the `sudo`
  group, whose rule asks for one, and has one rule of its own.

Everything is kept in `~/.local/share/ubuntu-dev-config-cert`, outside the
repo: the ISO, the base image, the VM the last run left, and the certification
key. That is about 14 GB before a run and about 26 GB after one.

**The certification key** is `id_ed25519_rama_certvm` in that directory. It
has no passphrase, because nobody is there to type one, and it opens only the
VM. Its public half is in
[private_dot_ssh/private_authorized_keys.tmpl](private_dot_ssh/private_authorized_keys.tmpl),
on a line written for the account `certuser` alone. The rebuild replaces
`~/.ssh/authorized_keys`, so without that line `certify.sh` could not log in
again to verify the machine. If the key is lost, delete `base.qcow2`, run
`prepare-base-vm.sh`, which makes a new key and prints its public half, and
put that in the template.

**The network.** The VM is on QEMU's user-mode network, which needs no root
and no bridge, and is reached through a port on rama's loopback address. QEMU
is given the subnet `192.168.76.0/24`, so the VM sees rama as `192.168.76.2`.
The rebuild's firewall admits ssh from `192.168.0.0/16` alone, so the rule is
exercised as rama has it, and `certify.sh` can still log in after the firewall
is on.

## Principle: conventional Ubuntu

rama is set up the way an Ubuntu administrator would expect. Software comes
from the first of these sources that has it:

1. **The Ubuntu archive, with `apt`.** This is the default for everything.
2. **The vendor's own apt repository**, when the archive lacks the software or
   carries a version too old to use.
3. **mise**, only for what neither of the first two provides: language
   runtimes at pinned versions, and command-line tools with no apt package.
4. **snap**, only for GUI applications that none of the first three provides.

Being conventional takes priority over matching the Mac. Where the two
conflict, rama follows Ubuntu practice and accepts that the commands differ
from `neuromancer`. The Mac uses Homebrew and asdf; rama uses neither.

Two consequences of the principle:

- **No Homebrew.** It works on Linux, but it is not how Ubuntu machines are
  managed, and it installs its own copies of libraries that builds can pick up
  by accident.
- **No snap for command-line tools.** Snap puts commands in `/snap/bin`, which
  only login shells have on `PATH`, so `ssh rama 'some-tool'` would not find
  them. Snaps also update on their own schedule. Snap is acceptable for GUI
  applications.

## The stack

| What | Source | Declared in |
| --- | --- | --- |
| Compilers, libraries, services, zsh, sshd, and every tool Ubuntu carries | apt, Ubuntu archive | [apt-packages.txt](apt-packages.txt) |
| VS Code, `gh`, the 1Password app and CLI, Claude Code, mise, Chrome, Slack, Typora, Docker Engine, Tailscale, Rex | apt, vendor repositories | script `before_03_vendor_apt_repositories` |
| Ruby, Node, Python, Go, Rust | mise | [dot_config/mise/config.toml](dot_config/mise/config.toml) |
| Command-line tools with no apt package, including chezmoi and topgrade, and shellcheck, whose apt package is behind the newest release | mise | the same file |
| VS Code extensions | `code --install-extension` | [vscode-extensions.txt](vscode-extensions.txt) |
| GUI applications with no apt source | snap | [snap-packages.txt](snap-packages.txt) |
| The powerlevel10k zsh theme, and the `jcouball/scripts` utilities | git checkouts kept by chezmoi | [.chezmoiexternal.toml](.chezmoiexternal.toml) |
| The MesloLGS NF font the prompt needs | files downloaded once by chezmoi, from GitHub or, when that fails, jsDelivr | [.chezmoiexternal.toml](.chezmoiexternal.toml) |
| Dock launchers for web pages, and their icons | chezmoi | [dot_local/share/private_applications](dot_local/share/private_applications), [dot_local/share/icons](dot_local/share/icons) |
| The dock's pinned launchers and settings | gsettings | [dock-favorites.txt](dock-favorites.txt), [dock-settings.txt](dock-settings.txt) |
| Config files | chezmoi | the `dot_*` files |

[Why each vendor repository is there](#why-each-vendor-repository-is-there)
gives the reason for each package in the second row.

### What mise installs, and how

mise's own registry covers most tools and downloads them from the project's
GitHub releases. Four entries in the config use a different route:

- `npm:@github/copilot` and `npm:markdownlint-cli` are npm packages, installed
  with the Node that mise provides.
- `pipx:checkov` is a Python package. The registry's `checkov` entry downloads
  a release binary that is not published for every architecture.
- `github:` entries (`dblab`, `git-trim`, `mq`) are not in the registry and are
  installed straight from the project's GitHub releases.

Runtimes are pinned to exact versions. Tools are set to `latest`.

**Ruby and Python are precompiled.** mise downloads a prebuilt Ruby and Python
where one exists, which takes seconds. Ruby still loads the system's OpenSSL,
and gems with native extensions compile against apt's headers. To build Ruby
from source against apt's libraries, run `mise settings set ruby.compile true`
before installing it.

## Repository layout

```text
README.md                          this document (ignored, not deployed)
CLAUDE.md                          how an agent works in this repo (ignored)
LICENSE.txt                        MIT (ignored)
.chezmoi.toml.tmpl                 asks the machine's name once, at init
.chezmoiexternal.toml              powerlevel10k, the jcouball/scripts utilities, the MesloLGS NF font
.chezmoiignore                     keeps the ignored files out of the home directory
.gitattributes                     * text=auto eol=lf
.lychee.toml                       how the static check has lychee read links: offline, headings checked
.markdownlint.yml                  the rules the static check has markdownlint apply
.gitignore
.githooks/pre-commit               stops a commit on main or stable
.githooks/pre-push                 stops a push to stable of a commit that was not certified
.github/                           the static check, its tests, and the workflow that runs it

apt-packages.txt                   what script 01 installs with apt (ignored)
snap-packages.txt                  what script 06 installs with snap (ignored)
vscode-extensions.txt              what script 05 installs into VS Code (ignored)
dock-favorites.txt                 the dock's pinned launchers; script 11 sets them (ignored)
dock-settings.txt                  the dock's settings; script 11 sets them (ignored)
sshd-rama.conf                     sshd settings; script 09 installs it (ignored)
sudoers-verify-reads               the sudo rule for verify.sh; script 15 installs it (ignored)
ufw-rules.txt                      firewall rules; script 10 adds them (ignored)

dot_zshenv                         every zsh: PATH, with mise's shims; PAGER and GIT_PAGER for commands
dot_zprofile                       login shells: applies .zshenv again
dot_zshrc                          interactive shells: p10k, mise activate, completions, aliases
dot_p10k.zsh                       the prompt
empty_dot_zlogin                   empty
dot_profile / dot_bash_profile / dot_bashrc    bash, with the same PATH as .zshenv

dot_gitconfig                      identity, editor, pager
dot_gitignore / dot_gitignore_global
private_dot_ssh/private_config     outbound ssh; the private keys are not managed
private_dot_ssh/private_authorized_keys.tmpl   the public keys that open rama
dot_config/mise/config.toml        the runtimes and tools mise installs
dot_config/topgrade.toml           update policy
dot_config/rex/init.lua            Rex's config file, which sets nothing yet
dot_pip/pip.conf / pip.conf.external
empty_dot_irbrc
dot_local/bin/executable_dock-capture     copies the live dock into the two dock files
dot_local/share/private_applications/     dock launchers for web pages
dot_local/share/icons/                    their icons

dot_claude/settings.json           Claude Code: plugins, model, permissions
dot_claude/CLAUDE.md               Claude Code: communication preferences, and how to work on each machine

.chezmoiscripts/                   the fifteen scripts in the table under "Scripts"

certification/
  prepare-base-vm.sh               makes the base image a run starts from
  autoinstall.yaml                 the unattended install that script hands to Ubuntu's installer
  certify.sh                       rebuilds in a clone of the base image, then verifies
  vm-lib.sh                        what those two scripts share; sourced, not run
  verify.sh                        checks outcomes, in the VM and on rama
  record.sh                        tags the certified commit with the result and moves stable
  logs/                            transcripts (gitignored)
```

"(ignored)" marks a file `.chezmoiignore` keeps out of the home directory.
chezmoi skips the entries that begin with a dot without being told.

### Scripts

chezmoi runs these in order during `chezmoi apply`. All but script 13 are
`run_onchange_`, so each runs again only when its rendered content changes.
Script 13 is `run_`, and runs on every apply.

| Script | What it does | Re-runs when |
| --- | --- | --- |
| `before_00_set_host_name` | Stops on a machine that is not amd64; `hostnamectl set-hostname`, and fixes `/etc/hosts` | the host name answer changes |
| `before_01_apt_install` | Installs the missing packages from `apt-packages.txt`, upgrading none; checks sshd is running; adds the user to the `kvm` group; turns `thermald` off on a machine that is not a laptop | `apt-packages.txt` changes |
| `before_02_set_login_shell` | Makes zsh the login shell | the script changes |
| `before_03_vendor_apt_repositories` | Registers the vendor apt repositories and installs their packages; pins `rex` to Rex's repository; adds the user to the `docker` group; checks tailscaled is running, and says when Tailscale is not signed in | the script changes |
| `after_04_mise_install` | `mise install`, then verifies nothing declared is missing | the mise config changes |
| `after_05_vscode_extensions` | Installs the missing extensions from `vscode-extensions.txt` with one `code` command, run up to three times while any is missing | `vscode-extensions.txt` changes |
| `after_06_snap_install` | Installs the missing snaps from `snap-packages.txt`; skips itself where snapd is not running | `snap-packages.txt` changes |
| `after_07_terminal_font` | Rebuilds the font cache and sets the Ptyxis font to MesloLGS NF; fails outside a desktop session, so a later apply retries | the script changes |
| `after_08_hide_zfs_member` | Installs a udev rule that makes udisks ignore ZFS pool members, so the dock and Files stop listing the root pool as an unmountable `rpool` volume; skips the reload where udevd is not running | the script changes |
| `after_09_sshd_lockdown` | Installs `sshd-rama.conf` as an sshd drop-in, checks it with `sshd -t` and `sshd -T`, rolls it back if either fails, and reloads sshd; fails on a key line without `restrict` | `sshd-rama.conf` or the key file changes |
| `after_10_firewall` | Blocks inbound connections with ufw, adds the rules in `ufw-rules.txt`, and enables the firewall; skips itself where ufw cannot run | `ufw-rules.txt` changes |
| `after_11_dock` | Sets the dock's pinned launchers to `dock-favorites.txt` and its settings to `dock-settings.txt`, resetting every other dock setting to its default; fails outside a desktop session, so a later apply retries | either list changes |
| `after_12_mouse_scroll` | Turns on natural scrolling for the mouse wheel; skips itself where GNOME is not installed, and fails outside a desktop session, so a later apply retries | the script changes |
| `after_13_git_hooks_path` | Sets `core.hooksPath` to `.githooks` in the chezmoi source, so git runs [the hooks](#the-hooks) there | every apply |
| `after_14_rex` | Enables `rex.socket` for the account and turns on lingering; stops on a copy of the Rex units in `~/.config/systemd/user`; has the server read `init.lua` again; skips itself where systemd is not running | the script or `dot_config/rex/init.lua` changes |
| `after_15_verify_sudo_rule` | Installs `sudoers-verify-reads` as `/etc/sudoers.d/verify-reads`, after `visudo -c` accepts it, and removes it again if `visudo -c` objects to something with it in place that it did not object to without it; skips itself where sudo is not installed | `sudoers-verify-reads` changes |

`before_` scripts run before chezmoi writes any file; `after_` scripts run
after, because script 04 reads `~/.config/mise/config.toml` and script 09
needs `~/.ssh/authorized_keys` in place before it turns passwords off.

## Which shell

zsh is the login shell, and script `before_02_set_login_shell` sets it. The
prompt is [powerlevel10k](https://github.com/romkatv/powerlevel10k).

### PATH is set in .zshenv

`ssh rama 'ruby -v'` starts a zsh that is neither a login shell nor
interactive. That shell reads `.zshenv` and nothing else, so `.zshenv` is the
only file that can put mise's Ruby on `PATH` for a command run over ssh. It
does so with mise's shims directory.

Interactive shells also run `mise activate` from `.zshrc`, which manages `PATH`
directly and applies a project's own `mise.toml` or `.tool-versions` on `cd`.

### Commands run without a pager

A command run through Rex or ssh does not page its output, because `.zshenv` sets
`PAGER` and `GIT_PAGER` to `cat` in a non-interactive shell. An interactive shell
still pages.

## Remote access over SSH

Other machines on the LAN or the tailnet run commands and tests on rama over
ssh. A session
logs in as `james`, who has sudo and is in the `docker` group, so a login is
close to root access. Three things limit who gets one, the same three
[windows-dev-config](https://github.com/jcouball/windows-dev-config) uses:

- **Keys only.** [sshd-rama.conf](sshd-rama.conf) is installed as
  `/etc/ssh/sshd_config.d/00-rama.conf`. It allows public keys alone, so the
  account password does not open a session, and it refuses root.
- **Keys from this repo.** chezmoi writes `~/.ssh/authorized_keys` from
  [private_dot_ssh/private_authorized_keys.tmpl](private_dot_ssh/private_authorized_keys.tmpl).
  Each line must start with `restrict` or `restrict,pty`; script 09 fails the
  apply on any other.
- **LAN and tailnet only.** ufw blocks every inbound connection except the
  rules in [ufw-rules.txt](ufw-rules.txt), which allow port 22 from
  `192.168.0.0/16` and from IPv6 link-local addresses. A machine on the tailnet
  reaches port 22 with no rule, because ufw does not filter the tailnet. See
  [Tailscale](#tailscale).

Forwarding is off. `DisableForwarding yes` covers ports, the agent, X11, and
tunnels, and no key option can turn it back on. Use `scp` or `sftp` to move
files; both still work.

There is one key for rama, `id_ed25519_rama`, used for rama alone. Its private
half is kept in 1Password as an SSH Key item of the same name, and on the
primary development machine, which is Neuromancer. Another machine holds a
copy only while it is the primary development machine, and the copy comes off
when it stops being that. A copy on a machine that travels should have a
passphrase, so a stolen copy of the file is useless on its own. A copy on a
machine that stays at home has none, so it works after a restart with nobody
there to type one. Nothing here can enforce either.

**The firewall does not cover Docker.** Docker publishes ports with its own
packet-filter rules, which run ahead of ufw's, so `docker run -p 8080:80` is
reachable from the network whatever `ufw-rules.txt` says. To keep a container
private, publish it on the loopback address: `-p 127.0.0.1:8080:80`.

**The firewall blocks everything else inbound from the LAN.** A dev server or
Redis on rama is unreachable from another machine on the LAN until it has a
rule. See [Open a port](#open-a-port). Connections from rama to itself,
outbound connections, ping, and `rama.local` name lookups need no rule.

### The sudo rule for verify.sh

sudo asks for the account's password, with one exception.
[sudoers-verify-reads](sudoers-verify-reads) is installed as
`/etc/sudoers.d/verify-reads`, and lets the account run these commands as root
without one:

| Command | What `verify.sh` reads with it |
| --- | --- |
| `sshd -T -C user=<account>,host=client,addr=192.168.0.2` | The settings sshd will apply to a login, whatever the files say |
| `ufw status verbose` | Whether the firewall is on, and its defaults |
| `ufw show added` | The firewall's rules |
| `visudo -c` | Whether sudo's whole configuration is sound |
| `ls -ln /etc/sudoers.d` | The names, owners and modes there: that a killed install left nothing behind, and that every file is root's with mode 440 |
| `cat /etc/sudoers.d/verify-reads` | The rule itself, to compare with the repo's |

They are there so that the full check can be made by something with no
terminal to type a password at: an agent, or `record.sh` run by one. Before the
rule, those checks were warnings in such a session, and `record.sh` refuses a
run with a warning.

**Each command changes nothing and prints settings, not secrets.** `sshd -T`
reads the host keys to start, which is why it needs root, and prints none of
them.

**The arguments are fixed.** sudo runs each command with exactly the arguments
in the file. `sudo ufw disable` asks for the password, and so do `sshd -T`
with any other option, `visudo` with anything but `-c`, and `ls` of any other
folder or with other options. A rule that named `sshd` alone would let the account run
`sshd -f <file>` as root, which reads a file of the caller's choosing.

**Nothing else changes.** Every other sudo command asks for the password,
`chezmoi apply` and `chezmoi update` included. Their scripts install packages
and write sshd's and the firewall's settings, and a rule wide enough to cover
that would be root without a password for anything running as the account.
[dev-config issue 18](https://github.com/jcouball/dev-config/issues/18) looks
at a way to do that safely.

rama's sudo is sudo-rs, which wants a backslash before each `=` and `,` in an
argument.

**The install is built not to leave sudo broken.** A sudoers file that does not parse
can stop sudo working, and then nothing run through sudo could remove it. So
script 15 does the whole install in one root shell. It writes the file under a
name sudo does not read and has `visudo -c` accept it. It moves any earlier
copy of the rule aside and asks `visudo -c` what it objects to with no rule in
place. Then it renames the new file into place and asks again. The rule stays
if the whole configuration passes, or if the second check fails exactly as the
first did: the same exit status and the same complaints. A check that was
itself killed counts as no answer. Otherwise the same shell puts back what was
there before, and prints both answers.

It does not ask for a clean answer, because another file there may already
draw a complaint. The case that showed this is from a Mac, where mac-dev-config
runs the same script: Amphetamine Power Protect installs a sudoers file with
mode 644, which classic `visudo -c` fails on though sudo reads the file. rama
has no such file and its sudo-rs does not object to that mode, but the script
does not rely on either.

That shell also puts things back if it is stopped partway, by a failing step
or a signal, and ignores further signals until it has finished doing so. If it
is killed outright, it cannot, and the next run puts back the copy it had
moved aside before doing anything else.

That is the one case with no guarantee. The next run goes through sudo, so it
works only if sudo still runs with whatever the killed shell left in place. If
sudo refuses, put the copy back from a root shell that does not depend on
sudo, such as recovery mode:

```bash
mv /etc/sudoers.d/verify-reads.old /etc/sudoers.d/verify-reads
```

With no `verify-reads.old` there, the machine had no rule before, so remove
`/etc/sudoers.d/verify-reads` instead.

**`verify.sh` reports what the install leaves alone.** The install puts the
rule in even where another file already draws a complaint from `visudo -c`.
`verify.sh` runs `visudo -c` on the whole configuration and fails on any
complaint, whoever's file it is about. It also fails while a
`verify-reads.old` or `verify-reads.new` is in `/etc/sudoers.d`, which only an
install that was killed outright leaves. And it fails if any file in
`/etc/sudoers.d` is not root's with mode 440: classic `visudo -c` objects to
that itself, but rama's sudo-rs does not.

**`verify.sh` reads the installed file back** and compares it with the repo's,
ignoring any password typed earlier in the session, so a pass means the rule
itself answered. It cannot see whose the file is, because the folder is
closed to the account. sudo reads no sudoers file that root does not own, so a
rule that answers is in a file that is root's.

**If the rule goes missing,** `verify.sh` fails its check and `record.sh` asks
for the password. `chezmoi apply` alone does not put it back, because script
15 runs again only when the rule's text changes. Clear its record first:

```bash
chezmoi state delete --bucket=entryState \
  --key="$HOME/.chezmoiscripts/15_verify_sudo_rule.sh"
sudo -v && chezmoi apply
```

### Tailscale

rama is on a tailnet, the Tailscale network the other machines are signed in
to, and has the name `rama` there. That is what makes `ssh rama` work from
outside the LAN. Script 03 registers Tailscale's apt repository and installs
the package. The package enables `tailscaled`, which starts at boot, so rama is
back on the tailnet after a restart with nobody logged in.

**Signing in is done by hand, once.** It needs a browser:

```bash
sudo tailscale up
```

Open the address it prints on any machine and approve the login. Then, in the
[admin console](https://login.tailscale.com/admin/machines), turn off key
expiry for rama. With it on, rama leaves the tailnet after 180 days and has to
be signed in again at its console. Script 03 says when rama is signed out, and
`verify.sh` fails on it.

A rebuilt rama comes back as a new machine. Delete the old entry in the admin
console first, or the new one is named `rama-1` and `ssh rama` reaches nothing.

**ufw does not filter the tailnet.** Tailscale adds its own packet-filter
rules, ahead of ufw's, that accept what arrives on its interface,
`tailscale0`. So a machine on the tailnet reaches every port rama listens on,
whatever `ufw-rules.txt` says, the same way a port Docker publishes is
reachable. Tested on 2026-11-26 with a listener on port 8099 and no rule for
it: reachable from Neuromancer and from sophon over the tailnet, blocked from
sophon over the LAN.

What limits the tailnet is who is on it. Only machines signed in to this
tailnet can send anything, and the tailnet's access rules, in the admin
console, say which of them may reach which ports. Those rules are not managed
here, and by default they allow everything. They are left that way on purpose,
because only the owner's devices are signed in to the tailnet, and each may
reach the others. To keep a service off the tailnet, bind it to the loopback
address or to rama's LAN address.

**Check a machine that has restarted with `ssh <name> hostname`, not
`tailscale ping`.** From the Mac app, `tailscale ping` to a machine that has
just restarted fails until some other connection is made to it. See
[dev-config#7](https://github.com/jcouball/dev-config/issues/7).

### Rex

[Rex](https://www.superlogical.com/rex/) is a terminal with a server behind
it. The server holds the sessions, so a terminal opened on rama from another
machine keeps running when that machine disconnects or sleeps, and can be
picked up again later. rama has the server only, because there is no Linux
client yet.

**Clients connect over ssh, and nothing else.** A client runs
`rex -S ssh://rama ...`, which logs in with the key and `Host` block the
client already has and runs `rex` here. The server listens on a socket in the
account's runtime directory and on no network port, so it needs no firewall
rule, and what limits an ssh login limits this.

**Script 03 installs the package and script 14 turns the server on.** The
package ships a personal server as two systemd user units, `rex.socket` and
`rex.service`, and enables neither. Script 14 enables `rex.socket`, so the
first connection starts the server, and turns on lingering for the account.
It does not run `rex server install`, which can write its own copies of the
units to `~/.config/systemd/user`. A copy there is used instead of the
package's and does not change when the package does. Script 14 stops if it
finds one.

**`~/.config/rex/init.lua` is managed and sets nothing**, so a change to
Rex's config file on rama shows in `chezmoi status`. The server reads the
file when it starts and at `rex config reload`, which script 14 runs when the
file changes. A reload the server refuses fails the apply. `verify.sh` checks
the file with `rex config check`.

**Lingering keeps the account's services running with nobody logged in.**
Without it systemd stops the server, and every program in its terminals, a few
seconds after the last login session ends. With it the socket is there from
boot. It applies to the account's other user services as well, not only Rex.

**The package installs more than is used.** It also brings a `rex` system
account, system units for a shared server and a login server, a PAM file for
the login server, `/etc/ssh/ssh_config.d/50-rex.conf`, and two terminfo
entries. The system units stay off, and `verify.sh` fails if one is on. The
ssh file applies to every account's outgoing ssh. It sets `TERM` to
`xterm-256color` for a connection made from a Rex terminal to a host that
does not know Rex's terminal type.

**An upgrade does not restart the server.** topgrade upgrades the package
with the rest of apt's. A server that is running keeps the version it started
with, because a restart ends every session. Restart it when nothing in it
matters:

```sh
systemctl --user daemon-reload
systemctl --user restart rex.service
```

`rex server stop` does not last here, because with the socket enabled the
next connection starts the server again. `journalctl --user -u rex` has its log.

### Set up a client

The key is already listed in `private_dot_ssh/private_authorized_keys.tmpl`, so a
client needs only its own copy of the private half. Nothing changes on rama.
The client is the primary development machine, so set one up when a machine
takes that role. When it gives the role up, take the key off it as
[Connect from rama to another machine](#connect-from-rama-to-another-machine)
describes for rama: `ssh-add -d` if the agent holds it, then delete the file.

On the client, save the private key from the `id_ed25519_rama` item in
1Password to `~/.ssh/id_ed25519_rama`. 1Password hands the key over without a
passphrase. On a client that travels, give the copy one; on a client that
stays at home, leave out the `ssh-keygen -p` line:

```bash
chmod 600 ~/.ssh/id_ed25519_rama
ssh-keygen -p -f ~/.ssh/id_ed25519_rama
```

Add an entry to the client's `~/.ssh/config`. `UseKeychain` is for a Mac, and
stores the passphrase in the Keychain so commands run without a prompt; leave
it out elsewhere.

```text
Host rama
  HostName rama
  User james
  IdentityFile ~/.ssh/id_ed25519_rama
  IdentitiesOnly yes
  ForwardAgent no
  AddKeysToAgent yes
  UseKeychain yes
```

`rama` is the name rama has on the tailnet, so the block works from anywhere
the client has a network. It needs Tailscale running on the client and on
rama. See [Tailscale](#tailscale). With it off at either end, name the LAN
address from a client on the LAN: `ssh -o HostName=rama.local rama`.

Check from the client: `ssh rama 'ruby -v'` prints mise's Ruby.

### Connect from rama to another machine

rama can open `neuromancer`, `cortex` and `sophon` by name once it holds the
key for that machine. The private keys are kept on the primary development
machine, which is Neuromancer. rama normally holds none, so `ssh cortex` from
rama is refused until it is given the key. It holds the keys only while it is
the primary development machine, and they come off when it stops being that.

To give rama the key for cortex:

1. On Neuromancer, copy the key to rama:

   ```bash
   scp ~/.ssh/id_ed25519_cortex rama:.ssh/
   ssh rama 'chmod 600 ~/.ssh/id_ed25519_cortex'
   ```

2. On rama, take the passphrase off rama's copy:

   ```bash
   ssh-keygen -p -f ~/.ssh/id_ed25519_cortex
   ```

   It asks for the old passphrase, and twice for a new one. Press Enter both
   times. The copy on Neuromancer keeps its passphrase.

3. On rama, connect: `ssh cortex`.

For another machine, use its name in place of `cortex`.

**rama's copies have no passphrase, because rama stays at home.** A copy with
none works straight after a restart, with nobody logged in, and nothing is
typed. What a passphrase would protect is the file, if it were stolen or
copied, and anything running as `james` on rama can use a key without a
prompt either way. A machine that travels keeps the passphrase on its copies.

**There is no `AddKeysToAgent` in rama's ssh config,** so ssh gives no key to
the agent by itself. A key with no passphrase gains nothing there, and a key
the agent holds goes on working after its file is deleted. With none in the
agent, deleting the file takes the key away. sophon's config leaves it out
too.

**A copy that keeps its passphrase is asked for on every connection** until
it is in rama's ssh-agent. Add it once:

```bash
ssh-add ~/.ssh/id_ed25519_cortex
```

systemd starts that agent for the user, at `$XDG_RUNTIME_DIR/openssh_agent`.
A shell reached over ssh is not told where it is, so `.zshenv` and `.bashrc`
set `SSH_AUTH_SOCK` to it when nothing else has. A value that is already set
is kept, because the desktop session is given GNOME's agent, at
`$XDG_RUNTIME_DIR/gcr/ssh`. An ssh session never arrives with one, because
rama's sshd refuses agent forwarding (`DisableForwarding yes`). `ssh -A rama`
gets rama's own agent like any other session.

Once means once for as long as someone is logged in. The agent belongs to the
user's systemd instance, which stops when the last session of `james` ends,
at the desktop or over ssh, and takes the unlocked keys with it. After that,
run `ssh-add` again.

**A host's key is recorded the first time rama connects to it,** without a
question, and checked every time after that (`StrictHostKeyChecking
accept-new`). When a machine has been rebuilt its key is new, and ssh refuses
the connection with "REMOTE HOST IDENTIFICATION HAS CHANGED". Having confirmed
the rebuild is the reason, remove the old key and connect again:

```bash
ssh-keygen -R cortex
```

**To take a key away from rama,** look first at what the agent holds, take
the key out if it is there, and then delete the file:

1. List the agent's keys: `ssh-add -l`. `ssh-keygen -lf <file>` prints a
   key's fingerprint, to compare with those lines.
2. If the key is listed, take it out:

   ```bash
   ssh-add -d ~/.ssh/id_ed25519_cortex
   ```

   Left in, the agent's copy goes on working for as long as the agent runs,
   however the key got there. Skip this step for a key that is not listed,
   because `ssh-add -d` then fails with `agent refused operation`.
3. Delete the file:

   ```bash
   rm ~/.ssh/id_ed25519_cortex
   ```

`ssh-add -d` reads the key from its file, so it fails once the file is gone.
If it already is, `ssh-add -D` empties the agent, or `ssh-add -d` takes a
`.pub` file made from that key's line in `ssh-add -L`.

Do this in a session that reaches the agent the key was given to. An ssh
session into rama and a terminal at its desktop use different agents, so a
key used from both has to be removed in both.

The config reaches each machine by its tailnet name, so Tailscale has to be
running on rama and on the machine being opened.

### Replace a key

Replacing the key locks out every machine that holds a copy, normally only
the primary development machine, until it has the new private half.

Make the new key on any machine. `ssh-keygen` asks for a passphrase; give it
one.

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_rama -C id_ed25519_rama
```

Replace the private key in the `id_ed25519_rama` item in 1Password. In a
checkout of this repo, open `private_dot_ssh/private_authorized_keys.tmpl` and
replace rama's key line, the one after `{{- else }}`, with the line this
prints. The line above it is the certification VM's key and stays as it is.
Then commit and push:

```bash
printf 'restrict,pty %s\n' "$(cat ~/.ssh/id_ed25519_rama.pub)"
git commit private_dot_ssh/private_authorized_keys.tmpl -m "Replace rama's SSH key"
git push
```

On rama, run `chezmoi update`, at the machine or over a session that is
already open, because the old key stops working once its line is gone. Then
repeat [Set up a client](#set-up-a-client) on each machine that held the old
key.

### Revoke a key

Delete its line from `private_dot_ssh/private_authorized_keys.tmpl` and run
`chezmoi apply`. sshd reads the file on every login, so the key stops working
at once, on every machine that holds a copy. A session the key already opened
stays open. `loginctl list-sessions` lists them and
`sudo loginctl terminate-session ID` ends one.

### Change the primary development machine

One machine at a time is the primary development machine, the one the
configuration repos are worked on from. Today it is Neuromancer. Any of the
four can take the role. What follows the role, on rama:

| What | While rama has the role | While it does not |
| --- | --- | --- |
| The other machines' ssh keys | a copy of each, with no passphrase | none |
| `gh` | logged in | logged out |

rama's chezmoi source follows `main` either way, and its
[deploy key](#deploy-key) stays.

`gh` holds the account's GitHub login, which can write to every repository the
account can. So it is logged in only where the work needs it, like the keys.
rama needs it for nothing else, because `record.sh` pushes with the
[deploy key](#deploy-key), and `chezmoi update` fetches a public repo.

topgrade runs the same either way. Its `gh` extensions step reports `SKIPPED`
where `gh` is logged out.

The new machine takes the role before the old one gives it up, so the keys can
be copied from one to the other.

**When rama takes the role:**

1. Give it the key of each other machine:
   [Connect from rama to another machine](#connect-from-rama-to-another-machine).
2. In a terminal at rama's desktop, run `gh auth login`. The login goes into
   the desktop keyring, which an ssh session can read only while james is
   logged in at the desktop.

**When rama gives the role up:**

1. Take the other machines' keys away, as the same section says: `ssh-add -d`
   if the agent holds it, then delete the file. The deploy key is not one of
   them and stays, because `record.sh` pushes with it.
2. Run `gh auth logout`, at the desktop or in an ssh session while james is
   logged in there.

**Then say where the role went.** Each of the three READMEs names the primary
development machine, in this section and wherever it says "which is
Neuromancer". Change those. Then update the 1Password secure note "Lost or
stolen machine, and drive disposal", which lists what each machine holds.

### Open a port

Add a line to `ufw-rules.txt`, then `chezmoi apply`. A line is the arguments to
`ufw`:

```text
allow from 192.168.0.0/16 to any port 3000 proto tcp
```

`sudo ufw status` shows the rules in force. For a port needed once, run `sudo
ufw allow ...` by hand and delete the rule afterwards.

A machine on the tailnet needs no rule. See [Tailscale](#tailscale).

### Close a port

Delete the line from `ufw-rules.txt`, then remove the rule by hand: `sudo ufw
status numbered` lists the rules, and `sudo ufw delete N` removes one. Script
10 adds rules and never removes them.

### Change sshd's settings

Edit `sshd-rama.conf`, then `chezmoi apply`. Script 09 installs the file,
checks it with `sshd -t`, and checks with `sshd -T` that passwords are still
off. If either check fails it puts the previous file back and fails the apply.
An edit made directly in `/etc/ssh/sshd_config.d/00-rama.conf` lasts until the
next apply that runs the script.

## Deploy key

`chezmoi update` fetches this repo over https with no credential, because the
repo is public. A push needs one. `gh`'s login is kept in the desktop keyring,
which an ssh session can read only while james is logged in at rama's desktop.
After a restart with nobody logged in, a push over ssh fails with
`could not read Username`.

So rama has a deploy key, an ssh key that GitHub accepts for this repo alone,
with write access. Only a push from the chezmoi source uses it. It is there so
a certification can be recorded as a tag from an ssh session
([issue 16](https://github.com/jcouball/ubuntu-dev-config/issues/16)).

| What | Where |
| --- | --- |
| Private key, no passphrase | `~/.ssh/id_ed25519_ubuntu_dev_config_deploy` on rama |
| Public key | this repo's deploy keys on GitHub, titled `rama: push certified tags`, with write access |
| GitHub's host keys | `~/.ssh/known_hosts` on rama |
| Push URL and ssh command | the git config of the chezmoi source, `~/.local/share/chezmoi/.git/config` |

The key has no passphrase because the push runs with nobody there to type one.

**None of this is managed by chezmoi.** The key is a secret made by hand on the
machine, and the two settings are in the chezmoi source's own git config, which
a new `chezmoi init` does not have. After a rebuild, set it up again with a new
key and delete the old one from GitHub. The key is not in 1Password, because
it is useful on rama alone, and making a new one takes less time than
restoring it.

**What the key can do.** Read this repo, and push to it. What it is for is
the two things `record.sh` pushes: a new `certified/` tag, and `stable` moved
forward. It can also create, move and delete any other tag, and any branch
other than `main` and `stable`. It cannot change `main`, which takes changes
only through a pull request. It cannot move or delete a `certified/` tag, or
delete `stable` or move it backwards, because rulesets stop both, for
everyone. It opens nothing in any other repo.

So a stolen key could move `stable` forward to a commit of its own making, and
a rebuild would then clone that commit.

### Set up the deploy key

On rama, make the key:

```bash
ssh-keygen -t ed25519 -N "" -C "rama deploy key for ubuntu-dev-config" \
  -f ~/.ssh/id_ed25519_ubuntu_dev_config_deploy
```

Register its public half with write access, in a browser and not with `gh`.
Print it, and copy the one line:

```bash
cat ~/.ssh/id_ed25519_ubuntu_dev_config_deploy.pub
```

On GitHub, open this repo's
[Settings, Deploy keys](https://github.com/jcouball/ubuntu-dev-config/settings/keys)
and choose **Add deploy key**. Give it the title `rama: push certified tags`,
paste the line, tick **Allow write access**, and add it.

**Why not `gh repo deploy-key add`.** GitHub deletes a deploy key along with
the token that made it: "If the deploy key is created with an OAuth app token,
revoking the token will also delete the deploy key"
([REST API, deploy keys](https://docs.github.com/en/rest/deploy-keys/deploy-keys)).
`gh`'s login is such a token. This key and sophon's were first registered with
`gh`, and both were found missing on 2026-12-02, the day after every `gh`
token of the account was revoked. sophon's `record.ps1` stopped at its push
check with `Permission denied (publickey)`. A key added in the browser belongs
to no token. Listing and deleting keys with `gh` is safe, and each `gh`
command in this section names the repo with `-R`, so it runs from any machine
where `gh` is logged in.

Add GitHub's host keys. They come from GitHub's API over https, so they are not
taken on trust from the first ssh connection:

```bash
curl -fsSL https://api.github.com/meta \
  | jq -r '.ssh_keys[] | "github.com \(.)"' >> ~/.ssh/known_hosts
chmod 600 ~/.ssh/known_hosts
```

Point pushes from the chezmoi source at the key. The fetch URL stays https, so
`chezmoi update` is unchanged:

```bash
cd "$(chezmoi source-path)"
git config --local remote.origin.pushurl git@github.com:jcouball/ubuntu-dev-config.git
git config --local core.sshCommand \
  "ssh -i ~/.ssh/id_ed25519_ubuntu_dev_config_deploy -o IdentitiesOnly=yes -o BatchMode=yes"
```

Check it from an ssh session, with nobody logged in at the desktop. This pushes
nothing:

```bash
cd "$(chezmoi source-path)"
GIT_TERMINAL_PROMPT=0 git push --dry-run origin HEAD:refs/tags/certified/push-check
```

It prints a line that ends `[new tag]         HEAD -> certified/push-check`.

If it prints `Permission denied (publickey)` instead, GitHub refused what ssh
offered. That has two ends, and the message is the same for both:

- **The key file on rama.** `core.sshCommand` names it. ssh says on the lines
  above when it could not use the file: `Identity file ... not accessible`
  when it is not there, and `UNPROTECTED PRIVATE KEY FILE` when others can
  read it, which `chmod 600` mends. When neither is printed, check that it is
  still the key GitHub has:
  `ssh-keygen -y -f ~/.ssh/id_ed25519_ubuntu_dev_config_deploy` prints its
  public half.
- **The key on GitHub.** Settings, Deploy keys has to list that public half,
  with write access.
  `gh repo deploy-key list -R jcouball/ubuntu-dev-config` shows the same,
  where `gh` is logged in. This is the end that was missing on 2026-12-02.

`record.sh` can stop with the same message, for the same two reasons. It does
not run this check. After it has read the run's result and checked the commit,
the trees and the chezmoi source, and before `verify.sh` on rama, it tries the
push it is about to make, as a dry run: the new tag, and `stable` with it when
`stable` is to move.

`~/.ssh/config` is managed by chezmoi and is not involved, because the key is
named in `core.sshCommand`, not in a `Host` block.

### Replace the deploy key

Delete the old key from GitHub, then from rama:

```bash
gh repo deploy-key list -R jcouball/ubuntu-dev-config
gh repo deploy-key delete <id> -R jcouball/ubuntu-dev-config
rm ~/.ssh/id_ed25519_ubuntu_dev_config_deploy ~/.ssh/id_ed25519_ubuntu_dev_config_deploy.pub
```

Then make and register a new one as in
[Set up the deploy key](#set-up-the-deploy-key). The host keys and the two git
settings are still in place, so finish with the dry-run push.

### If the deploy key is compromised

Treat the key as compromised if rama's disk, a backup of james's home
directory, or the key file itself has been somewhere it should not be.

1. **Delete the key from GitHub first.** GitHub refuses it from that moment.
   This can be done from any machine where `gh` is logged in, or in a browser
   under the repo's Settings, Deploy keys:

   ```bash
   gh repo deploy-key list -R jcouball/ubuntu-dev-config
   gh repo deploy-key delete <id> -R jcouball/ubuntu-dev-config
   ```

2. **Look for pushes you did not make.** The repo's
   [Activity](https://github.com/jcouball/ubuntu-dev-config/activity) page
   lists every push, including branches and tags that were created or deleted.
   `main` cannot have been changed, and no `certified/` tag can have been
   moved or deleted. `stable` can have been moved forward, and a new tag
   made. Check that `stable` is a commit of `main` with a `certified/` tag you
   made:

   ```bash
   git fetch origin
   git merge-base --is-ancestor origin/stable origin/main && echo "stable is on main"
   git tag --points-at origin/stable
   git ls-remote --tags origin
   ```

   If `stable` is somewhere it should not be, do not rebuild from it. Putting
   it back means turning its ruleset off first.

3. **Make a new key**, as in [Replace the deploy key](#replace-the-deploy-key).
4. **Find out how the key got out.** It was readable by anything that could
   read james's files on rama, and so was everything else in that home
   directory.

## Updates

Three things change the packages on rama, and each has one job.

| | What it does | When |
| --- | --- | --- |
| `chezmoi apply` | Installs what is in the lists and missing from the machine | When a list changed |
| `topgrade` | Upgrades everything already installed | When you run it |
| Ubuntu's `unattended-upgrades` | Installs security updates | Daily, with no action from you |

**chezmoi installs and never upgrades.** Both apt scripts pass `--no-upgrade`,
and the extension and snap scripts skip what is installed, so adding one item
to a list never upgrades the others as a side effect. If a list has not changed, its
script does not run.

**chezmoi never uninstalls.** Deleting a line from a list leaves the package on
the machine. Remove it by hand.

**topgrade is the upgrade path.** [dot_config/topgrade.toml](dot_config/topgrade.toml)
limits it to these steps:

- `system`: `apt update`, `apt dist-upgrade`, `apt clean`, and `apt
  autoremove`. This covers Ubuntu's archive and every vendor repository, so
  everything script 03 installs, mise itself included, upgrades here. It asks
  for the sudo password. The `autoremove` comes from `cleanup =
  true` and removes packages that were installed only as dependencies and are
  no longer needed.
- `vscode`: updates the extensions.
- `chezmoi`: pulls this repo and applies it.
- `shell` and `github_cli_extensions`.
- `custom_commands`: one command, named `mise`, which runs `mise plugins
  update` and then `mise upgrade --yes`. The upgrade moves tools set to
  `latest` forward. Runtimes pinned to an exact version do not move.

**topgrade does not run `mise prune`.** topgrade's own `mise` step is left out
of the list, because with `cleanup = true` it runs `mise prune` after the
upgrade, and topgrade has no setting that turns cleanup off for one step. The
`mise` command above runs the step's other two commands.

`mise prune` keeps a version only if a config file that mise has read asks for
it. Those files are the global config, and the `mise.toml` or `.tool-versions`
of each project mise has been run in. It deletes every other installed
version. That takes a Ruby installed by hand for one test run. It also takes a
version pinned by a project mise has never been run in, because mise learns of
a project's pin the first time it runs there. Run it by hand, and run
`mise prune --dry-run` first to see what it would remove.

**`unattended-upgrades` covers security fixes between topgrade runs.** Ubuntu
enables it by default. It applies security updates from Ubuntu's own archive
only, not regular updates and not vendor repositories. Those wait for
topgrade.

**Snaps are not topgrade's job.** snapd refreshes them itself, several times a
day.

**Nothing here moves rama to the next Ubuntu release.** 26.10 is an interim
release, supported for nine months, until about July 2027. Before then, move
to 27.04 with `sudo do-release-upgrade`, run by hand.

**A new release means a new base image.** The certification VM runs the
release rama runs. After the upgrade, run
`./certification/prepare-base-vm.sh --replace`. Until then `record.sh` stops,
because the clean machine and rama are on different releases. See
[The base image](#the-base-image).

## Ownership decisions

### Why each vendor repository is there

| Package | Why not the Ubuntu archive |
| --- | --- |
| `code` | Not in the archive |
| `gh` | The archive has 2.46.0, more than two years old |
| `1password` | Not in the archive |
| `1password-cli` | Not in the archive |
| `claude-code` | Not in the archive |
| `mise` | Not in the archive |
| `typora` | Not in the archive |
| `docker-ce` and its plugins | The archive has `docker.io`, Ubuntu's own build; Docker's repository has Docker's releases and the Compose and Buildx plugins |
| `tailscale` | Not in the archive |
| `rex` | The archive's `rex` is another program, the Perl tool (R)?ex |
| `google-chrome-stable` | Not in the archive |
| `slack-desktop` | Not in the archive |

Claude Code follows the repository's `latest` channel, the same channel Claude
Code checks for updates, so its "Update available" notice means `topgrade` has
an upgrade to install. The `stable` channel runs about a week behind and skips
releases with major regressions. To switch, change the URI and suite in script
03 from `latest` to `stable`.

The script checks the Claude Code and Docker signing keys against the
fingerprints Anthropic and Docker document. The other keys are fetched
over HTTPS from the vendor, as each vendor's own instructions do.

The 1Password app, Chrome, and Slack are published for amd64 only, and amd64
is the one architecture this repo configures and certifies. The first script of
a rebuild, `before_00_set_host_name`, stops on any other, before anything is
installed.

**Rex shares its name with a package in the archive.** Ubuntu's `rex` is
(R)?ex, a Perl automation tool, and its version number is the higher one, so
apt would choose it. The script writes `/etc/apt/preferences.d/rex` with two
records: `rex` from Rex's repository gets priority 1001, and any other `rex`
gets -1, which means never. So (R)?ex cannot be installed on rama. The second
record is there for `unattended-upgrades`, which installs from Ubuntu's
repositories only and, by the account of Rex's own install script, would
otherwise replace Rex with (R)?ex as an upgrade. The file is the one that
script writes. See [Rex](#rex).

**Docker is Docker Engine, not Docker Desktop.** Desktop runs the engine inside
a virtual machine, which Linux does not need. The script adds the user to the
`docker` group, so `docker` runs without `sudo`, including in a command started
over ssh. Membership of that group is equivalent to root access.

**Some packages register their vendor's repository themselves.** apt refuses to
update when two files define one repository with different keys, and warns on
every update when they differ in any other way. The script avoids a second
definition in each case:

| Package | What it does | What the script does |
| --- | --- | --- |
| `1password` | Rewrites `1password.sources` on every install and upgrade | Uses the same file name |
| `google-chrome-stable` | Rewrites `google-chrome.sources` on every install and upgrade | Uses the same file name |
| `slack-desktop` | A daily cron job writes `slack.list` | Turns the cron job's switch off in `/etc/default/slack` |

For 1Password and Chrome, the file on disk is the package's version after an
install or upgrade and the script's version after the script runs. Both work.

## Static check

Every pull request to `main` has to pass a check that GitHub Actions runs on
an Ubuntu runner. The `main` ruleset requires the job named "Static check". It
reads the repository and applies nothing, and it knows nothing about what any
script does.

The branch also has to be up to date with `main`. When `main` has moved since
the check ran, GitHub asks for the branch to be updated, and the check runs
again on the result.

| Step | What it looks at | What fails it |
| --- | --- | --- |
| render | every `*.tmpl`, with `chezmoi execute-template`, with the host name `rama` | a template that does not render |
| bash -n | every shell script, the rendered ones included: `*.sh`, and a file whose first line names `sh` or `bash`; and bash's startup files, `dot_bashrc` and the like | a syntax error |
| zsh -n | every zsh file: `*.zsh`, a file whose first line names `zsh`, and zsh's startup files, `dot_zshrc` and the like | a syntax error |
| shellcheck | the same files | any finding, notes included |
| validate | every `*.toml`, `*.json`, `*.yml` and `*.yaml`, the rendered ones included, by having chezmoi read it | a file that does not parse |
| links | every `*.md`, with [lychee](https://lychee.cli.rs), as `.lychee.toml` says | a link to a file that is not in the repo, or to a heading its file does not have |
| markdown | every `*.md` but the agent files, with [markdownlint](https://github.com/DavidAnson/markdownlint), as `.markdownlint.yml` says | any finding: a line over 90 characters outside a table or a code block, a code block with no language, a heading level skipped, and the rest of its rules |

Run it on rama before pushing, from the checkout being changed:

```bash
./.github/static-check.sh
```

It needs git, chezmoi, shellcheck, zsh, lychee and markdownlint on the `PATH`
and stops if one is missing, so that a local run and the pull request's run
check the same things. rama has zsh from `apt-packages.txt`, and shellcheck,
lychee and markdownlint from mise. Rendering reads the machine it runs on,
because a template may call a program, as `.chezmoi.toml.tmpl` calls
`hostname`.

The two runs can still differ in one way. rama's shellcheck, lychee and
markdownlint move to the newest release when `mise upgrade` or topgrade
runs, and the runner installs the newest release on every run. When a new
release adds a finding and rama has not been upgraded since, the pull
request's run fails first.

An exception to a shellcheck finding is a `# shellcheck` comment beside the
line, with its reason, as `certification/record.sh` has.

The markdown step leaves out the agent files: any `CLAUDE.md`, and everything
under `dot_claude`. They are copied between the config repos or written by a
tool, and their layout is not this repo's to change. Their links are still
checked.

**It does not replace the certification.** A passing check says the files are
well formed. It does not say a rebuild works, because it applies nothing.
[Re-certify the rebuild](#re-certify-the-rebuild) says what needs a run before it
reaches `stable`, and a change that passes here needs it exactly as before.

**It does not replace testing the change either.** What it cannot find:

- **Anything that is only wrong when it runs.**
- **Anything but a syntax error in a zsh file or a startup file.** Those get
  `zsh -n` or `bash -n` and no lint, because shellcheck does not read zsh, and a
  startup file has no first line to say which shell to lint it for.
- **A broken link to another repo or to a web page.** The links step follows
  no web address, so a heading renamed in mac-dev-config can still break a
  link from this README.

**The pieces.** `.github/static-check.sh` is the check.
`.github/workflows/continuous_integration.yml` gets the newest release of
chezmoi, of shellcheck, of lychee and of markdownlint and runs it, on pull
requests to `main` and by hand
(`gh workflow run "Continuous Integration" --ref <branch>`).
`.github/static-check.tests.sh` shows that each kind of mistake above makes
the check fail. `.lychee.toml` and `.markdownlint.yml` hold the settings of
the two Markdown steps. chezmoi does not apply a file or a directory in the
source whose name begins with a dot, so none of these reaches rama's home
directory.

## Certification

An empty `chezmoi status` shows that the files chezmoi manages on rama match
the repo. It does not show that the repo can make a rama out of a fresh
install. So [Rebuild from nothing](#rebuild-from-nothing) is run in a virtual
machine that starts as Ubuntu Desktop straight from its installer, and the
result is checked there.

Certification has four scripts:

- `certification/prepare-base-vm.sh` makes the base image, a fresh install of
  the Ubuntu release rama runs, in a virtual machine.
- `certification/certify.sh` clones the base image, runs
  [Rebuild from nothing](#rebuild-from-nothing) in the clone, then runs
  `verify.sh` in it.
- `certification/verify.sh` checks a machine by its outcomes: what is
  installed, what is set, what resolves. It also runs on rama itself.
- `certification/record.sh` records a certification as a tag on the commit,
  and moves `stable` to it.

All four run on rama. The VM is an amd64 guest run with KVM, which an Apple
silicon Mac cannot do at a usable speed.

[Re-certify the rebuild](#re-certify-the-rebuild) says how to run one, and
[The base image](#the-base-image) how to make the machine a run starts from.

### What certification cannot cover

A pass in the VM leaves four things untested:

- **The Tailscale sign-in.** It takes a person and a browser, so the VM is
  never signed in. `verify.sh` reports this one check as `SKIP` for the account
  `certuser`, and counts it as excluded. For any other account a Tailscale
  that is not signed in is a `FAIL`. A run in the VM ends with 1 excluded, and
  `verify.sh` on rama itself covers it.
- **The other steps done by hand afterwards**, which
  [Rebuild from nothing](#rebuild-from-nothing) lists. No check covers them.
- **What the desktop shows.** The terminal font, the dock and the mouse are set
  and read back as settings. Nobody signs in at the VM's desktop to see them.
- **Real hardware.** The VM has QEMU's devices, not rama's.

## Secrets

This repo is public. A value committed and deleted in the next commit is
still in the history, in every clone, and in GitHub's API. Rotation is the only
remedy.

No secret is kept in it. No template reads 1Password and no file is encrypted.
The keys this README describes are made or copied by hand.

| Secret | Where it is kept |
| --- | --- |
| The private half of rama's login key, `id_ed25519_rama` | 1Password, and the primary development machine. See [Remote access over SSH](#remote-access-over-ssh) |
| The deploy key | rama alone, and not 1Password. See [Deploy key](#deploy-key) |

[private_dot_ssh/private_authorized_keys.tmpl](private_dot_ssh/private_authorized_keys.tmpl)
holds public keys, which are safe to publish.

### If a machine is lost or stolen

The steps for a lost or stolen machine, and for a drive or a machine that
leaves the house for repair, sale or recycling, are in the 1Password secure
note "Lost or stolen machine, and drive disposal". They are not here because
this repo is public.

## Deliberately not managed

Each of these is left out on purpose. The linked section has the detail.

- **Secrets and keys.** No secret is in this repo, and no template reads
  1Password. The private half of rama's login key is kept in 1Password and on
  the primary development machine, and the deploy key is made by hand on rama.
  See [Secrets](#secrets).
- **VS Code settings.** Settings Sync carries them, and is turned on by hand
  after a rebuild. The repo declares only which extensions are installed, in
  [vscode-extensions.txt](vscode-extensions.txt). Settings Sync carries the
  extensions as well, and
  [Install a VS Code extension](#install-a-vs-code-extension) says what follows
  from running both.
- **Desktop settings, apart from three.** The repo sets the dock, the font of
  the Ptyxis terminal, and natural scrolling for the mouse wheel.
  [Scripts](#scripts) lists the three scripts. Every other GNOME setting is as
  Ubuntu ships it, or set by hand.
- **The tailnet's access rules.** They are set in Tailscale's admin console
  and allow every machine on the tailnet to reach every other.
  See [Tailscale](#tailscale).
- **Signing in to Tailscale.** It needs a person and a browser. The repo
  installs the package and checks that the daemon is running.
  [Tailscale](#tailscale) has the step by hand.
- **Per-project dependencies.** A project's Gemfile, `package.json`, and its
  own `mise.toml` or `.tool-versions` belong to that project's repo.
- **Uninstalling.** chezmoi installs what a list gains and removes nothing
  when a list loses a line. See
  [Uninstall a package or tool](#uninstall-a-package-or-tool).

## Differences from mac-dev-config

| | neuromancer (macOS) | rama (Ubuntu) |
| --- | --- | --- |
| System packages and most tools | Homebrew | apt |
| Language runtimes | asdf, `.tool-versions` | mise, `config.toml` |
| VS Code extensions | Brewfile `vscode` lines | `vscode-extensions.txt` |
| powerlevel10k | Homebrew formula | git checkout kept by chezmoi |
| Claude Code | Homebrew cask | Anthropic's apt repository |
| 1Password, Chrome, Slack, Typora | Homebrew casks | each vendor's apt repository |
| Docker | Docker Desktop, a Homebrew cask | Docker Engine, from Docker's apt repository |
| Tailscale | the app on a MacBook, the daemon from a Homebrew formula on a Mac with no battery | the package from Tailscale's apt repository |
| What limits ssh to the LAN and the tailnet | sshd's `AllowUsers` | ufw for the LAN; the tailnet is not filtered |
| `PATH` setup | `.zprofile` | `.zshenv`, because of ssh |

Not carried over, because they are macOS-only:

- App Store apps, and every cask not named in the table above.
- The OpenJDK link script (Java comes from apt's `default-jdk`) and the Amphetamine
  Power Protect script.
- `scutil`, `plutil`, `xcrun`, `path_helper`, `java_home`, and the Amazon Q
  blocks in the shell files.
- The `sophon` and Proxmox entries in the ssh config. Their keys live on the
  Mac.

rama has no PostgreSQL server. The Mac has `postgresql@17`, and rama has only
`libpq-dev`, the headers the `pg` gem builds against.

## Not done yet

- **A rebuild of rama.** The procedure has run to completion in a fresh
  install of Ubuntu 26.10 Desktop in a VM, with every script doing its work,
  and `verify.sh` checks the outcome on rama as it stands. rama itself has not
  been rebuilt from nothing by these scripts, and the VM has QEMU's devices,
  not rama's.
- **GitHub rate limits.** mise asks the GitHub API for release information.
  The certification runs did not hit the unauthenticated limit. If a rebuild
  does, set `GITHUB_TOKEN` and run `chezmoi apply` again.
