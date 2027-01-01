# Communication preferences

- Plain, direct language in all output — prose, chat replies, commit
  messages. No flattery, no praise without reason, no AI writing tells.
  For substantial prose editing, the unslop skill is the authority.
- In documentation, say what happens and which file or setting causes
  it, then stop. Two or three complete sentences at most is usually
  enough. The reason goes in the commit message or the pull request,
  unless a reader would break something without it.
- In a code comment, say only what the code does not show, which is
  usually why it is there. One or two complete sentences is usually
  enough. If the code is clear without a comment, leave it out.
- In documentation and code comments, name the thing instead of writing
  "both" or "it". To shorten, remove content, not words from sentences.
- Never add co-author trailers to commit messages.
- Never add "Generated with Claude Code" attribution (or any AI
  attribution) to GitHub issues, comments, or any other content.
- When reporting completed work, state what changed in a sentence or
  two — no recaps or restated plans.
- Match response length to the question; simple questions get direct
  answers without headers or sections.
- Challenge incorrect assumptions directly and explain why.
- When presenting three or more findings, options, risks, decisions,
  questions, or actions, assign each a short code (F1, O1, R1, D1,
  Q1, A1). Keep codes stable through the conversation. Skip codes
  for short, simple answers.
- Banned phrases: "load-bearing", "the real tension",
  "worth stating plainly", "here's the honest truth".

# Machines

I have four machines. Each is on my home network and on my tailnet, so
each reaches the others by name from any network. This section is the
same on all four. `hostname` says which one you are on; the parts of a
machine's subsection that are about reaching it do not apply there.

| Name | System | Configured by |
| --- | --- | --- |
| Neuromancer | macOS, a MacBook, arm64 | jcouball/mac-dev-config |
| cortex | macOS, a desktop, arm64 | jcouball/mac-dev-config |
| rama | Ubuntu, x64 | jcouball/ubuntu-dev-config |
| sophon | Windows 11 Pro, x64 | jcouball/windows-dev-config |

## Every machine

- Each machine is reached by name: `neuromancer`, `cortex`, `rama`,
  `sophon`. `~/.ssh/config` has a block for each, with key auth. Rex
  and plain `ssh` both log in through it.
- The private keys are on one machine at a time, the primary
  development machine, so the machine you are on may hold no key for
  another. If a login is refused or asks for a password, say so and
  ask me. Never copy, move or create a private key, and never add
  a line to an `authorized_keys` file.
- `gh` is logged in on the primary development machine, and on a Mac
  that records certifications. `gh auth status` says whether the
  session you are in has a login. An ssh session into a Mac or sophon
  never has one, because it cannot read that machine's credential
  store, so run `gh` where you are, with `-R <owner>/<repo>` for
  another machine's repo. With no login, say so and ask me: logging
  in is mine to do.
- If a machine is unreachable, say so and ask me to run the command
  there. Never report a run that did not happen.
- Each machine's setup is managed by chezmoi from the repo in the
  table. The source on the machine is `~/.local/share/chezmoi`; reach
  it with `chezmoi git -- <args>`. Don't edit the source or a managed
  file in place: a change goes through a pull request in that repo,
  and its README says how changes are tested and certified.
- Before `chezmoi update` or `chezmoi apply`, run `chezmoi status`. A
  letter in its first column marks a file changed on the machine since
  chezmoi last wrote it, and chezmoi stops to ask before it overwrites
  one. Do not start, and never choose to overwrite it: tell me which
  file it is.
- When a certification run of one of those repos ends CERTIFIED, and
  the commit on `main` with the tree it built is applied on the
  machine, run that repo's record script without asking, and tell me
  afterwards. Compare trees, not SHAs: a rebase merge gives the commit
  a branch run built a new SHA. Record nothing else: not a run that
  failed, and not a commit with another tree.
- Check for an existing checkout before cloning a repo, and check its
  branch and status before changing anything: it may hold work in
  progress. Do test work in a scratch directory of its own under the
  home directory, never in those checkouts.
- Stop only processes you started, matched by process id and exact
  command line. Never stop processes by name: something else on the
  machine may own them.

## Working on another machine

Do remote work through Rex. Every machine has the `rex` command, and
the first connection to a machine starts a Rex server there. The
server holds the terminal a command runs in, so a job carries on when
the connection drops.

- **One session for each task.** Create it with a label that names the
  task, run everything in it, and end it once the result is reported:

  ```sh
  rex -S ssh://rama new agent-pr-123-tests
  rex -S ssh://rama run -s agent-pr-123-tests --wait --keep-open --json -- <command>
  rex -S ssh://rama capture -b <block id> --unwrap --trim
  rex -S ssh://rama kill agent-pr-123-tests
  ```

- **Write `rex -S ssh://<host>` out in every command.** zsh does not
  split a variable into words, so `R="rex -S ssh://rama"; $R run`
  fails with exit 127.
- **The exit status** of `run --wait` is the command's own. `--json`
  prints the id of the block the command runs in, and `--keep-open`
  keeps that block after the command ends, which `capture` needs.
- **`run -c <dir>` takes an absolute path,** or one relative to the
  home directory there. A `~` is not expanded, and a directory that
  does not exist is not an error: the command runs in the home
  directory and exits with its own status.
- **`capture` returns what the terminal showed:** standard output and
  standard error together, without colour codes. For output that is
  long or will be parsed, have the command write a file and fetch it.
- **Files go both ways with `rex cp`,** between this machine and one
  server, and with `-r` so do directories. The server's side starts
  with a colon and is relative to the home directory there:
  `rex -S ssh://rama cp -s <label> :<remote path> <local path>`.
  The copy needs a session on the server, so name the task's. Between
  two other machines, copy to this one and then on.
- **To test a branch that isn't pushed,** commit the work, check that
  `git status --short` prints nothing, and send the whole branch as a
  git bundle:

  ```sh
  git bundle create pr.bundle <branch>
  rex -S ssh://<host> cp -s <label> pr.bundle :<scratch directory>/pr.bundle
  ```

  Name the branch, not `HEAD`. In the scratch directory there, run
  `git clone -b <branch> pr.bundle <directory>`, and check that
  `git rev-parse HEAD` in the clone prints the commit the branch is at
  here. The clone has that branch only: add `main` or `--tags` to
  `git bundle create` if the test needs them. To send a later version,
  copy a new bundle over the old one, then run `git fetch origin` and
  `git checkout --detach origin/<branch>` in the clone.
- **A job of more than a few minutes:** leave out `--wait`, keep the
  block id, and collect the status later with
  `rex -S ssh://rama wait <block id>`.
- **When `run --wait` or `wait` fails, read the error text before
  anything else.** Exit 4 with "server went away" means the connection
  dropped and the job is still running: `wait` on its block again and
  the job's real status comes back.
- **The sessions on a server are mine as well as yours.** Act only on a
  session you created. `rex server stop` ends every session on the
  machine, so it is mine to run.
- **Plain `ssh` is the fallback,** for two cases: a task that needs
  administrator rights on sophon, where a Rex terminal has none, and a
  Rex command that itself fails, as distinct from the command it ran.
  Say in the report which of the two was used, and why.

## sophon (Windows)

- Windows 11 Pro, x64. Use it for testing on Windows.
- For a PR in a project that supports Windows, run the project's test
  suite on sophon when the change could behave differently there
  (process, signal, path, encoding, or file-system code; dependency or
  Ruby version changes). Skip it for docs-only changes. Record the
  result in the PR description. If sophon is unreachable, say so and
  ask me to run it; never report a Windows run that did not happen.
- The remote shell is PowerShell 7, not cmd or bash. Write remote
  commands in PowerShell syntax and wrap them in single quotes locally
  so the local shell does not expand `$` variables. Through Rex:
  `rex -S ssh://sophon run ... -- pwsh -NoProfile -Command '$PSVersionTable'`.
  Over ssh: `ssh sophon '$PSVersionTable'`.
  `&` backgrounds a job; chain with `;` or `&&`.
- `bash` on the PATH is the WSL launcher (Ubuntu, WSL 2), not Git Bash.
  Don't use it for Windows testing.
- Tools are managed by mise: Ruby (MRI, x64-mingw-ucrt, with `ridk`),
  Node, Python, Go, Java, Rust. Git for Windows and `gh` are installed.
- `C:\Users\james\sophon-config` is an old clone with uncommitted
  changes, not the chezmoi source: don't read the machine's
  configuration from it or edit it.
- An ssh session to sophon is an administrator session, and needs no
  password to act as one. A Rex terminal on sophon is not.

### Rubies and gems on sophon

- `mise` is on the PATH in a Rex terminal and in an ssh session:
  windows-dev-config keeps its `bin` folder on the user PATH.
  `mise ls ruby` lists the installed Rubies. If `mise` is ever not
  found, a winget upgrade has dropped the entry; call it by full path,
  `$env:LOCALAPPDATA\Microsoft\WinGet\Packages\jdx.mise_Microsoft.Winget.Source_8wekyb3d8bbwe\mise\bin\mise.exe`,
  and tell me.
- Call a Ruby by full path, to pick the version:
  `$env:LOCALAPPDATA\mise\installs\ruby\<version>\bin\ruby.exe`. When a
  run starts child `ruby` processes (rspec does), put that `bin`
  directory first on `$env:PATH` so the children use the same version.
- To test on a Ruby that isn't installed, run
  `mise install ruby@<version>` (for example `ruby@3.2`). It installs
  side by side in under a minute, changes no default, and needs no
  approval. Leave it installed for reuse, and tell me what was added.
- Never run `mise use -g` or `ridk install`: both change state other
  work on the machine depends on. Ask before installing a Ruby newer
  than the global one, because that repoints mise's `latest` alias.
- Install gems for a test run with `$env:BUNDLE_PATH` set to a scratch
  directory, not into the Ruby itself. If `bundle install` exits 1 only
  because its `mise reshim` hook failed, the gems are installed.
- A `Gemfile.lock` written by Bundler 4 does not load on Ruby 3.1. In
  the scratch copy, delete the lockfile and let Bundler 2 resolve, or
  run the tool without Bundler if its gems are already installed.

### Working on sophon

- Repos are cloned directly under `C:\Users\james` (for example
  `process_executer`, `ruby-git`, `jruby`). Check for an existing
  checkout there before cloning, and check its branch and status before
  changing anything: it may hold work in progress.
- Do test work in a scratch directory of its own under
  `C:\Users\james`, never in those checkouts.
- Never stop processes by name here (`Get-Process ruby | Stop-Process`,
  `taskkill /IM`).

### When plain ssh is used on sophon

A job run through Rex needs none of this: the Rex server holds it.

- Windows sshd kills everything a session started when the session
  closes, including `Start-Process` children. Start a job longer than
  a few minutes with `start-detached.ps1`, and collect the job's
  status from a later session with `wait-detached.ps1`:

  ```sh
  ssh sophon '& "$HOME\.local\bin\start-detached.ps1" -Log <log file> -- <program> <argument> ...'
  ssh sophon '& "$HOME\.local\bin\wait-detached.ps1" -Log <log file> -TimeoutSeconds 540; exit $LASTEXITCODE'
  ```

- The log file must not exist yet. The job ends the log with
  `DONE exit=<status>`, and `wait-detached.ps1` exits with that
  status. Without `; exit $LASTEXITCODE`, ssh returns 1 for every
  status but 0.
- The last line `wait-detached.ps1` prints starts with `DONE`,
  `TIMEOUT` or `LOST`. `TIMEOUT`, exit 124, means `-TimeoutSeconds`
  passed and the job is still running. `LOST`, exit 125, means the
  job's process is gone and the log has no `DONE` line.
- Without `-TimeoutSeconds`, `wait-detached.ps1` runs for as long as
  the job does. After `TIMEOUT` or a dropped connection, run
  `wait-detached.ps1` again.
- The job gets the environment of a new logon, not the environment of
  the ssh session. A variable set in the session, `$env:PATH`
  included, is not in the job. Set the variable in a `.ps1` file and
  start that file.
- The program is a `.ps1`, `.exe`, `.com`, `.bat` or `.cmd` file, and
  each argument reaches the program whole. "A long job over ssh" in
  windows-dev-config's README lists what `start-detached.ps1` refuses.
- A dropped connection does not kill a job that is already running, and
  ssh exits 255. Never pipe a long ssh command through `cut` or `tail`:
  the pipeline's exit status hides the 255. After a 255, reconnect and
  read the job's output before rerunning anything.
- In an ssh session on sophon, `ssh` and `ssh-add` have been seen not
  to return when their stderr is a pipe, which PowerShell's `2>&1`
  makes. Run them bare or with output sent to a file. A hung one stays
  running after the session ends: find it and stop it by process id.

## rama (Ubuntu)

- Ubuntu, x64. The remote shell is zsh. Tools are managed by mise
  (Ruby, Node, Python, Go, Rust), and Docker is installed.
- sudo needs my password, and a remote session cannot type it. Anything
  that needs sudo is mine to run. Ask me, and say what to run.
- `chezmoi update` asks for that password when a script that needs
  root runs. Look first: `chezmoi git -- pull`, then
  `chezmoi status --exclude=none`, and read each script it lists for
  `sudo`. Without the option, status hides the scripts that run on
  every apply. If none uses it, run `chezmoi apply`: `chezmoi update`
  would pull again, and apply commits you have not read. If one does,
  do not start: give me `sudo -v && chezmoi update` to run.
- ubuntu-dev-config's `certify.sh`, `verify.sh` and `record.sh` need no
  password and no terminal.

## Neuromancer and cortex (macOS)

- Both are Apple silicon Macs. The remote shell is zsh, and a command
  run through Rex or over ssh has Homebrew and mise on its `PATH`.
  Repos are cloned under `~/github/<owner>/<repo>`.
- sudo needs my password, and a remote session cannot type it. Anything
  that needs sudo is mine to run. Ask me, and say what to run.
- `chezmoi update` asks for that password when a script that needs
  root runs. Look first: `chezmoi git -- pull`, then
  `chezmoi status --exclude=none`, and read each script it lists for
  `sudo`. Without the option, status hides the scripts that run on
  every apply. One of those, script 09, is always listed and uses
  `sudo` only on cortex, when the Tailscale daemon has to be installed
  or loaded again: count it only when its own tests say so there.
  Script 02 does not call `sudo`, but Homebrew does, for a cask that
  comes as a package and for an App Store app. When 02 is listed, see
  what it would install:

  ```sh
  HOMEBREW_BUNDLE_NO_UPGRADE=1 brew-bundle-this-mac check --verbose \
    --file="$(chezmoi source-path)/dot_Brewfile"
  ```

  Count it if that names an App Store app, or a cask for which
  `brew info --cask <cask>` lists a `(Pkg)` or cannot answer. If no
  script counts, run `chezmoi apply`: `chezmoi update` would pull
  again, and apply commits you have not read. If one does, do not
  start: give me `sudo -v && chezmoi update` to run.
- mac-dev-config's `certify.sh`, `verify.sh` and `record.sh` need no
  password and no terminal.
- After a restart, cortex refuses key logins until its disk is
  unlocked, which takes my account password typed at a terminal. If
  `ssh cortex` is refused after a restart, or answers "This system is
  locked", tell me: the unlock is mine to do, and "After a restart" in
  mac-dev-config's README has the steps.
- Neuromancer is a laptop and sleeps. Asleep, it does not answer, and
  with its lid closed on battery the commands it has started stop
  partway, so ssh from it times out at random. Before blaming the
  network for that, check `pmset -g log` for `Clamshell Sleep` and
  `DarkWake`.
