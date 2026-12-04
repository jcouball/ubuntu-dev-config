#!/usr/bin/env bash
#
# Tests of the static check, .github/static-check.sh: that it passes on this
# checkout as it is, and that each kind of mistake it is there to find makes it
# fail and name the file.
#
#   ./.github/static-check.tests.sh
#
# It clones this checkout into a temporary folder, so what is checked is what
# is committed. Each case adds one file to the clone, runs the clone's own
# check, and takes the file away again. Nothing outside the temporary folder
# is written. Rendering reads this machine, as the check itself says.
#
# Each case prints "ok" or "FAIL". The exit code is 1 if any case failed.
#
# The one argument: the checkout to clone. Left out: the one this file is in.

set -u
set -o pipefail

repository="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

failures=0
work="$(mktemp -d "${TMPDIR:-/tmp}/static-check-tests.XXXXXX")"
trap 'rm -rf "$work"' EXIT
clone="$work/src"

# expect <name> <exit code> <a pattern one line of the output has to match>
# Reads $code and $output, which the caller has just set.
expect() {
  local problems=''
  [ "$code" -eq "$2" ] || problems="exit code $code, expected $2"
  if [ -n "$3" ] && ! grep -Eq -- "$3" <<<"$output"; then
    problems="${problems:+$problems; }no line matching: $3"
  fi
  if [ -z "$problems" ]; then
    echo "ok    $1"
  else
    failures=$((failures + 1))
    echo "FAIL  $1"
    echo "        $problems"
    grep -E '^(FAIL|          )|failed' <<<"$output" | sed 's/^/        | /'
  fi
}

run_check() {
  output="$("$clone/.github/static-check.sh" 2>&1)"
  code=$?
}

# with_file <name> <file> <content> <exit code> <pattern>
with_file() {
  printf '%b' "$3" >"$clone/$2"
  run_check
  rm -f "$clone/$2"
  expect "$1" "$4" "$5"
}

git -c advice.detachedHead=false clone -q "$repository" "$clone" || {
  echo "FAIL  git clone of $repository failed."
  exit 1
}

run_check
expect 'the checkout as it is passes' 0 '(^| )0 failed'

with_file 'a template that does not render fails' \
  'broken-template.txt.tmpl' '{{ if }}' \
  1 '^FAIL +render +broken-template\.txt\.tmpl'

with_file 'a template that reads data that is not there fails' \
  'broken-data.txt.tmpl' '{{ .noSuchKey.noSuchValue }}' \
  1 '^FAIL +render +broken-data\.txt\.tmpl'

with_file 'a shell syntax error fails' \
  'broken.sh' 'if then\n' \
  1 '^FAIL +bash -n +broken\.sh'

with_file 'a shell script told by its first line is checked' \
  'broken-hook' '#!/bin/sh\nif then\n' \
  1 '^FAIL +bash -n +broken-hook'

with_file 'a zsh script told by its first line is checked with zsh, not bash' \
  'broken-zsh-script' '#!/bin/zsh\nif then\n' \
  1 '^FAIL +zsh -n +broken-zsh-script'

# shellcheck disable=SC2016  # ${(U)HOME:t} is the file's content, and zsh's to expand.
with_file 'a zsh script that only zsh can read passes' \
  'zsh-only-script' '#!/bin/zsh\nprint -r -- ${(U)HOME:t}\n' \
  0 '^ok +zsh -n +zsh-only-script'

with_file 'a zsh startup file with a syntax error fails' \
  'dot_zlogout' 'if then\n' \
  1 '^FAIL +zsh -n +dot_zlogout'

with_file 'a file ending in .zsh with a syntax error fails' \
  'broken.zsh' 'if then\n' \
  1 '^FAIL +zsh -n +broken\.zsh'

with_file 'a bash startup file with a syntax error fails' \
  'dot_bash_logout' 'if then\n' \
  1 '^FAIL +bash -n +dot_bash_logout'

with_file 'a startup file with attributes ahead of its name is still told by it' \
  'private_dot_zlogout' 'if then\n' \
  1 '^FAIL +zsh -n +private_dot_zlogout'

with_file 'a syntax error in a rendered template fails' \
  '.chezmoiscripts/run_once_98_rendered.sh.tmpl' '{{ "if then" }}\n' \
  1 '^FAIL +bash -n +\.chezmoiscripts/run_once_98_rendered\.sh\.tmpl \(rendered'

# shellcheck disable=SC2016  # $1 is the file's content, not this script's.
with_file 'a shellcheck note fails' \
  'noted.sh' '#!/bin/sh\necho $1\n' \
  1 '^FAIL +shellcheck +noted\.sh'

# shellcheck disable=SC2016  # $1 is the file's content, not this script's.
with_file 'a shellcheck note in a rendered template fails' \
  '.chezmoiscripts/run_once_98_noted.sh.tmpl' '#!/bin/sh\necho {{ "$1" }}\n' \
  1 '^FAIL +shellcheck +\.chezmoiscripts/run_once_98_noted\.sh\.tmpl \(rendered'

with_file 'a JSON file that does not parse fails' \
  'broken.json' '{ "a": }' \
  1 '^FAIL +validate +broken\.json'

with_file 'a TOML file that does not parse fails' \
  'broken.toml' 'a = \n' \
  1 '^FAIL +validate +broken\.toml'

with_file 'a YAML file that does not parse fails' \
  'broken.yml' 'a: [1, 2\n' \
  1 '^FAIL +validate +broken\.yml'

with_file 'a rendered TOML file that does not parse fails' \
  'broken-rendered.toml.tmpl' '{{ "a = " }}' \
  1 '^FAIL +validate +broken-rendered\.toml\.tmpl \(rendered'

# The config template, on a machine that is already set up under another
# name, where chezmoi has a host name of its own to offer. A stand-in config
# gives it one, and one line is added to the template that is not TOML when
# the name is rama.
mkdir -p "$work/config/chezmoi"
printf '[data]\n    hostName = "elsewhere"\n' >"$work/config/chezmoi/chezmoi.toml"
# shellcheck disable=SC2016  # $hostName is the template's variable.
printf '%s\n' '{{ if eq $hostName "rama" }}broken = {{ end }}' >>"$clone/.chezmoi.toml.tmpl"
output="$(XDG_CONFIG_HOME="$work/config" "$clone/.github/static-check.sh" 2>&1)"
code=$?
git -C "$clone" checkout -q -- .chezmoi.toml.tmpl
expect 'the config template is rendered as rama, whatever this machine is called' \
  1 '^FAIL +validate +\.chezmoi\.toml\.tmpl \(rendered\)'

# A name with a letter outside ASCII, which git prints in quotes unless it is
# asked not to. \303\251 is the two bytes of an e with an acute accent.
accented="$(printf 'broken-\303\251')"
with_file 'a shell script with a letter outside ASCII in its name is checked' \
  "$accented.sh" 'if then\n' \
  1 "^FAIL +bash -n +$accented\\.sh"

with_file 'a template with such a name is rendered' \
  "$accented.txt.tmpl" '{{ if }}' \
  1 "^FAIL +render +$accented\\.txt\\.tmpl"

with_file 'a TOML file with such a name is read' \
  "$accented.toml" 'a = \n' \
  1 "^FAIL +validate +$accented\\.toml"

with_file 'a file with a space in its name is checked' \
  'has space.sh' 'if then\n' \
  1 '^FAIL +bash -n +has space\.sh'

# A backtick is a letter a file's name may have, and the one that ends a raw
# string in a template.
with_file 'a JSON file with a backtick in its name, and nothing wrong in it, passes' \
  'valid`name.json' '{ "a": 1 }\n' \
  0 '^ok +validate +valid`name\.json'

with_file 'a JSON file with a backtick in its name that does not parse fails' \
  'broken`name.json' '{ "a": }' \
  1 '^FAIL +validate +broken`name\.json'

# The same letter in the name of the folder the checkout is in. The check as
# a whole does not pass there, and should not: script 13's template writes the
# folder's name into a shell script between double quotes, where a backtick
# starts a command. Only the data files are looked at here.
mkdir "$work/odd\`folder"
git -c advice.detachedHead=false clone -q "$repository" "$work/odd\`folder/src"
output="$("$work/odd\`folder/src/.github/static-check.sh" 2>&1)"
if grep -Eq '^FAIL +validate ' <<<"$output"; then code=1; else code=0; fi
expect 'in a folder with a backtick in its name, the data files are still read' \
  0 '^ok +validate +\.chezmoiexternal\.toml'

# A tracked file deleted and not staged is still in git's list. It is left
# out, and is not a failure.
rm -f "$clone/certification/verify.sh"
run_check
git -C "$clone" checkout -q -- certification/verify.sh
if grep -q 'certification/verify\.sh' <<<"$output"; then
  code=99
fi
expect 'a tracked file that was deleted and not staged is left out' 0 '(^| )0 failed'

with_file 'a link to a heading the file does not have fails' \
  'broken-anchor.md' '# Title\n\n[gone](#no-such-heading)\n' \
  1 '^FAIL +links +broken-anchor\.md'

with_file 'a link to a file that is not there fails' \
  'broken-file-link.md' '# Title\n\n[gone](no-such-file.txt)\n' \
  1 '^FAIL +links +broken-file-link\.md'

with_file 'a link to a heading another file does not have fails' \
  'broken-far-anchor.md' '# Title\n\n[gone](README.md#no-such-heading)\n' \
  1 '^FAIL +links +broken-far-anchor\.md'

# A heading with a dash or an arrow in it has an anchor with two hyphens,
# which is how GitHub makes it.
with_file 'links that are good pass, to headings and to files' \
  'good-links.md' '# Title\n\n## A \342\200\224 b\n\n[one](#a--b) [two](README.md#contents) [three](apt-packages.txt)\n' \
  0 '^ok +links +good-links\.md'

with_file 'a link is followed from the folder its file is in' \
  'certification/links.md' '# Title\n\n[one](verify.sh) [two](../README.md#contents)\n' \
  0 '^ok +links +certification/links\.md'

with_file 'a link to a web address is not followed' \
  'web-link.md' '# Title\n\n[gone](https://no-such-host.invalid/page#nothing)\n' \
  0 '^ok +links +web-link\.md'

# With every Markdown file gone there is nothing to check, and that fails:
# a check that read nothing must not pass.
git -C "$clone" ls-files -z '*.md' | (cd "$clone" && xargs -0 rm -f)
run_check
git -C "$clone" checkout -q -- .
expect 'a checkout with no Markdown file fails' 1 '^FAIL +links +\*\.md'

with_file 'a Markdown file that skips a heading level fails' \
  'skipped-level.md' '# Title\n\n### Too deep\n' \
  1 '^FAIL +markdown +skipped-level\.md'

with_file 'a line over the length the rules allow fails' \
  'long-line.md' "# Title\n\n$(printf 'word %.0s' {1..30})\n" \
  1 '^FAIL +markdown +long-line\.md'

# An agent file has its links checked and is not linted: two top-level
# headings would be a finding anywhere else.
with_file 'a CLAUDE.md is not linted' \
  'certification/CLAUDE.md' '# One\n\n# Two\n' \
  0 '^ok +links +certification/CLAUDE\.md'

with_file 'a file under dot_claude is not linted' \
  'dot_claude/extra.md' '# One\n\n# Two\n' \
  0 '^ok +links +dot_claude/extra\.md'

with_file 'a broken link in an agent file still fails' \
  'dot_claude/broken.md' '# One\n\n[gone](#no-such-heading)\n' \
  1 '^FAIL +links +dot_claude/broken\.md'

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo 'all passed'
