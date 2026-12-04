#!/usr/bin/env bash
#
# The static check: what can be said about this repository without applying it.
#
#   ./.github/static-check.sh
#
# It knows nothing about what any script does. It finds every file by its name:
#
#   render      every *.tmpl, with `chezmoi execute-template`, once for each
#               name in NAMES below
#   bash -n     every shell script, the rendered ones included: *.sh, and a
#               file whose first line names sh or bash. Also bash's own
#               startup files, which have neither: dot_bashrc and the like.
#   zsh -n      every zsh file: *.zsh, a file whose first line names zsh, and
#               zsh's own startup files, dot_zshrc and the like
#   lint        the same files, with shellcheck. Every finding fails, notes
#               included. An exception is a `# shellcheck` comment beside
#               the line. (No comment line here begins with the tool's name:
#               the tool would read it as one of those comments.)
#   validate    every *.toml, *.json, *.yml and *.yaml, the rendered ones
#               included, by having chezmoi read it
#   links       every *.md, with lychee, as .lychee.toml says: a link to a
#               file in this repository, and a link to a heading. A link to
#               a web address, another repository included, is not followed.
#   markdown    every *.md but the agent files, with markdownlint, as
#               .markdownlint.yml says. The agent files are any CLAUDE.md and
#               everything under dot_claude: they are copied between the
#               config repositories or written by a tool.
#
# It applies nothing and changes nothing outside a folder of its own under the
# temporary directory, which it removes. Rendering reads the machine it runs
# on: a template may call a program, as .chezmoi.toml.tmpl calls `hostname`.
#
# WHAT IT DOES NOT FIND. Anything that is only wrong when it runs. And in a
# zsh file or a startup file, anything but a syntax error: those get zsh -n or
# bash -n and no lint, because shellcheck does not read zsh and a startup file
# has no first line to tell it which shell to lint for. Testing the change,
# and the certification, are what find the rest. "Static check" in the README
# says more.
#
# GitHub Actions runs this on every pull request
# (.github/workflows/continuous_integration.yml). It needs six tools on the
# PATH, git, chezmoi, shellcheck, zsh, lychee and markdownlint, and stops if
# one is missing: a step that is left out where its tool is not installed
# lets a local run pass that the pull request's run then fails.
#
# Each file prints "ok" or "FAIL". The exit code is 1 if anything failed.
#
# The one argument, for the tests: the repository to check. Left out: the one
# this script is in.

set -u
set -o pipefail

# What the templates need to render with no machine behind them. The config
# template asks one question, by PROMPT, and the other templates read the
# answer as DATA_KEY. Every template is rendered once for each of NAMES.
PROMPT='Host name'
DATA_KEY='hostName'
NAMES=(rama)

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
root="$(cd "$root" && pwd)"

passed=0
failed=0

ok() {
  passed=$((passed + 1))
  printf 'ok    %-10s %s\n' "$1" "$2"
}

# fail <step> <what> <why, which may be several lines>
fail() {
  failed=$((failed + 1))
  printf 'FAIL  %-10s %s\n' "$1" "$2"
  if [ -n "${3:-}" ]; then
    printf '%s\n' "$3" | sed '/^[[:space:]]*$/d; s/^/          /'
  fi
}

for tool in git chezmoi shellcheck zsh lychee markdownlint; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "FAIL  $tool is not on the PATH."
    exit 1
  fi
done
# Being on the PATH is not enough: a shim for a tool can be there with no
# version of the tool behind it.
if ! shellcheck_says="$(shellcheck --version 2>&1)"; then
  echo "FAIL  shellcheck is at $(command -v shellcheck) and does not run:"
  printf '%s\n' "$shellcheck_says"
  exit 1
fi

# Every file git knows of or would add: tracked, and new but not ignored. -z
# gives the names as they are, separated by NUL. Without it git prints a name
# that has a letter outside ASCII in quotes, with the letter as octal escapes,
# and that is not a path.
if ! git -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
  echo "FAIL  $root is not in a git repository."
  exit 1
fi
files=()
while IFS= read -r -d '' file; do
  files+=("$file")
done < <(git -C "$root" ls-files -z --cached --others --exclude-standard)
if [ "${#files[@]}" -eq 0 ]; then
  echo "FAIL  git lists no files in $root."
  exit 1
fi

# A tracked file that has been deleted and not yet staged is still listed.
deleted=()
while IFS= read -r -d '' file; do
  deleted+=("$file")
done < <(git -C "$root" ls-files -z --deleted)

is_deleted() {
  local name
  for name in ${deleted[@]+"${deleted[@]}"}; do
    [ "$name" = "$1" ] && return 0
  done
  return 1
}

work="$(mktemp -d "${TMPDIR:-/tmp}/static-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# What each later step looks at: the path to read, and the name to print.
check_paths=()
check_names=()
templates=()

for file in "${files[@]}"; do
  if [ ! -f "$root/$file" ]; then
    # Any other listed file that is not there fails: a file that could not be
    # found was not checked.
    is_deleted "$file" || fail find "$file" 'git lists this file and it is not there, so nothing in it was checked.'
    continue
  fi
  case "$file" in
    *.tmpl) templates+=("$file") ;;
    *)
      check_paths+=("$root/$file")
      check_names+=("$file")
      ;;
  esac
done

# --- render -------------------------------------------------------------------
number=0
for name in "${NAMES[@]}"; do
  if [ "${#NAMES[@]}" -eq 1 ]; then as='rendered'; else as="rendered as $name"; fi
  for file in ${templates[@]+"${templates[@]}"}; do
    number=$((number + 1))
    # A folder for each, so that two templates with one file name do not meet,
    # and the rendered file keeps the name its kind is told by.
    folder="$work/rendered-$number"
    mkdir "$folder"
    leaf="$(basename "$file")"
    out="$folder/${leaf%.tmpl}"
    # The name goes in as data for every template. On a machine that is
    # already set up chezmoi has a name of its own, and the data is what
    # replaces it.
    answer=(--override-data "{\"$DATA_KEY\":\"$name\"}")
    if [ "$file" = .chezmoi.toml.tmpl ]; then
      # The config template is rendered as `chezmoi init` renders it, with
      # the question answered as well, for a machine with no name yet. The
      # key is the prompt's text.
      answer+=(--init --promptString "$PROMPT=$name")
    fi
    if ! said="$(chezmoi execute-template --source "$root" "${answer[@]}" \
                   --file "$root/$file" --output "$out" 2>&1)" || [ ! -f "$out" ]; then
      fail render "$file ($as)" "$said"
      continue
    fi
    ok render "$file ($as)"
    check_paths+=("$out")
    check_names+=("$file ($as)")
  done
done

# --- bash -n and shellcheck -----------------------------------------------------
first_line_names_a_shell='^#!.*[/[:space:]](ba)?sh([[:space:]]|$)'
is_shell_script() {
  case "$1" in *.sh) return 0 ;; esac
  local first=''
  IFS= read -r first <"$1" 2>/dev/null || true
  [[ "$first" =~ $first_line_names_a_shell ]]
}

index=0
while [ "$index" -lt "${#check_paths[@]}" ]; do
  path="${check_paths[$index]}"
  name="${check_names[$index]}"
  index=$((index + 1))
  is_shell_script "$path" || continue

  if said="$(bash -n "$path" 2>&1)"; then
    ok 'bash -n' "$name"
  else
    fail 'bash -n' "$name" "$said"
  fi

  if said="$(shellcheck --format=gcc "$path" 2>&1)" && [ -z "$said" ]; then
    ok shellcheck "$name"
  else
    fail shellcheck "$name" "$said"
  fi
done

# --- zsh -n, and bash -n on bash's startup files ------------------------------------
# A shell's own startup files have no first line and no ending to tell them
# by, so they are told by name. A name in a chezmoi source can carry
# attributes ahead of dot_, as empty_dot_zlogin does.
zsh_startup_name='(^|_)dot_(zshrc|zprofile|zshenv|zlogin|zlogout)$'
bash_startup_name='(^|_)dot_(bashrc|bash_profile|bash_login|bash_logout|profile)$'
first_line_names_zsh='^#!.*[/[:space:]]zsh([[:space:]]|$)'

is_zsh_file() {
  local base first=''
  base="$(basename "$1")"
  case "$base" in *.zsh) return 0 ;; esac
  [[ "$base" =~ $zsh_startup_name ]] && return 0
  IFS= read -r first <"$1" 2>/dev/null || true
  [[ "$first" =~ $first_line_names_zsh ]]
}

index=0
while [ "$index" -lt "${#check_paths[@]}" ]; do
  path="${check_paths[$index]}"
  name="${check_names[$index]}"
  index=$((index + 1))
  if is_zsh_file "$path"; then
    step='zsh -n'
    said="$(zsh -n "$path" 2>&1)" && said_ok=1 || said_ok=0
  elif [[ "$(basename "$path")" =~ $bash_startup_name ]]; then
    step='bash -n'
    said="$(bash -n "$path" 2>&1)" && said_ok=1 || said_ok=0
  else
    continue
  fi
  if [ "$said_ok" -eq 1 ]; then
    ok "$step" "$name"
  else
    fail "$step" "$name" "$said"
  fi
done

# --- validate -------------------------------------------------------------------
# chezmoi reads the file's text with the function for its kind. The text goes
# in on standard input and not as a path written into the template: a path
# would have to be quoted there, and a backtick in a name ends a raw string.
index=0
while [ "$index" -lt "${#check_paths[@]}" ]; do
  path="${check_paths[$index]}"
  name="${check_names[$index]}"
  index=$((index + 1))
  case "$path" in
    *.toml) reader=fromToml ;;
    *.json) reader=fromJson ;;
    *.yml | *.yaml) reader=fromYaml ;;
    *) continue ;;
  esac
  if said="$(chezmoi execute-template --source "$root" --with-stdin \
               "{{ .chezmoi.stdin | $reader | toJson }}" <"$path" 2>&1 >/dev/null)"; then
    ok validate "$name"
  else
    fail validate "$name" "$said"
  fi
done

# --- links ----------------------------------------------------------------------
# Each Markdown file is given to lychee by name, so what is read is what git
# lists and nothing else in the folder. A link in a file is followed from that
# file's own folder.
markdown=0
index=0
while [ "$index" -lt "${#check_paths[@]}" ]; do
  path="${check_paths[$index]}"
  name="${check_names[$index]}"
  index=$((index + 1))
  case "$path" in *.md) ;; *) continue ;; esac
  markdown=$((markdown + 1))
  if said="$(lychee --config "$root/.lychee.toml" "$path" 2>&1)"; then
    ok links "$name"
  else
    fail links "$name" "$(printf '%s\n' "$said" | grep -E '^\[ERROR\]|^Error|error:' | sed "s|file://$root/||")"
  fi
done
# No Markdown file at all is a mistake in this script or in the checkout: the
# README is one.
if [ "$markdown" -eq 0 ]; then
  fail links '*.md' 'git lists no Markdown file, so no link was checked.'
fi

# --- markdown -------------------------------------------------------------------
index=0
while [ "$index" -lt "${#check_paths[@]}" ]; do
  path="${check_paths[$index]}"
  name="${check_names[$index]}"
  index=$((index + 1))
  case "$name" in
    CLAUDE.md | */CLAUDE.md | dot_claude/*) continue ;;
    *.md) ;;
    *) continue ;;
  esac
  if said="$(markdownlint --config "$root/.markdownlint.yml" "$path" 2>&1)"; then
    ok markdown "$name"
  else
    fail markdown "$name" "$(printf '%s\n' "$said" | sed "s|^$root/||")"
  fi
done

echo
echo "$passed ok, $failed failed"
[ "$failed" -eq 0 ]
