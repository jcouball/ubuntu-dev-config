# Communication preferences

- Plain, direct language in all output — prose, chat replies, commit
  messages. No flattery, no praise without reason, no AI writing tells.
  For substantial prose editing, the unslop skill is the authority.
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

- Reach another machine with `ssh neuromancer`, `ssh cortex`,
  `ssh rama` or `ssh sophon`. `~/.ssh/config` has a block for each,
  with key auth.
- The private keys are on one machine at a time, the primary
  development machine, so the machine you are on may hold no key for
  another. If `ssh <name>` is refused or asks for a password, say so
  and ask me. Never copy, move or create a private key, and never add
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
- Check for an existing checkout before cloning a repo, and check its
  branch and status before changing anything: it may hold work in
  progress. Do test work in a scratch directory of its own under the
  home directory, never in those checkouts.
- Stop only processes you started, matched by process id and exact
  command line. Never stop processes by name: something else on the
  machine may own them.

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
  so the local shell does not expand `$` variables:
  `ssh sophon '$PSVersionTable'`.
  `&` backgrounds a job; chain with `;` or `&&`.
- `bash` on the PATH is the WSL launcher (Ubuntu, WSL 2), not Git Bash.
  Don't use it for Windows testing.
- Tools are managed by mise: Ruby (MRI, x64-mingw-ucrt, with `ridk`),
  Node, Python, Go, Java, Rust. Git for Windows and `gh` are installed.
- `C:\Users\james\sophon-config` is an old clone with uncommitted
  changes, not the chezmoi source: don't read the machine's
  configuration from it or edit it.
- An ssh session to sophon is an administrator session, and needs no
  password to act as one.

### Rubies and gems on sophon

- `mise` is on the PATH in an ssh session: windows-dev-config keeps its `bin`
  folder on the user PATH. `mise ls ruby` lists the installed Rubies. If
  `mise` is ever not found, a winget upgrade has dropped the entry; call it
  by full path,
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

### Working on sophon over ssh

- Repos are cloned directly under `C:\Users\james` (for example
  `process_executer`, `ruby-git`, `jruby`). Check for an existing
  checkout there before cloning, and check its branch and status before
  changing anything: it may hold work in progress.
- Do test work in a scratch directory of its own under
  `C:\Users\james`, never in those checkouts. To test a branch that
  isn't pushed, send it as a git bundle
  (`git bundle create pr.bundle main..<branch>`, naming the branch, not
  `HEAD`), clone the existing checkout into the scratch directory, and
  `git fetch` the bundle there.
- Windows sshd kills everything a session started when the session
  closes, including `Start-Process` children. For a job longer than a
  few minutes, start it detached with
  `Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = ...; CurrentDirectory = ... }`,
  using the full path from `(Get-Command pwsh).Source` (a bare `pwsh`
  fails with ReturnValue 9). Have the job write a log file that ends
  with a `DONE` line, and poll the log with short separate ssh calls.
- A dropped connection does not kill a job that is already running, and
  ssh exits 255. Never pipe a long ssh command through `cut` or `tail`:
  the pipeline's exit status hides the 255. After a 255, reconnect and
  read the job's output before rerunning anything.
- In an ssh session on sophon, `ssh` and `ssh-add` have been seen not
  to return when their stderr is a pipe, which PowerShell's `2>&1`
  makes. Run them bare or with output sent to a file. A hung one stays
  running after the session ends: find it and stop it by process id.
- Never stop processes by name here (`Get-Process ruby | Stop-Process`,
  `taskkill /IM`).

## rama (Ubuntu)

- Ubuntu, x64. The remote shell is zsh. Tools are managed by mise
  (Ruby, Node, Python, Go, Rust), and Docker is installed.
- sudo needs my password, and an ssh session cannot type it. Anything
  that needs sudo is mine to run: `chezmoi update` and
  ubuntu-dev-config's `certification/record.sh` among them. Ask me,
  and say what to run.

## Neuromancer and cortex (macOS)

- Both are Apple silicon Macs. The remote shell is zsh, and a command
  run over ssh has Homebrew and asdf on its `PATH`. Repos are cloned
  under `~/github/<owner>/<repo>`.
- sudo needs my password, and an ssh session cannot type it. Anything
  that needs sudo is mine to run: mac-dev-config's
  `certification/record.sh`, and `chezmoi update` when a script in it
  asks for sudo. Ask me, and say what to run.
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
