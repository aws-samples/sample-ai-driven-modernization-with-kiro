#!/bin/sh
# Installer for the aws-modernize skill (macOS, Linux, WSL).
#
# From a clone:    ./install.sh --harness claude,codex,kiro --project /path/to/workspace
# From a release:  curl -fsSL https://github.com/<owner>/<repo>/releases/latest/download/install.sh \
#                    | sh -s -- --harness claude
#
# Project install, paths relative to the project directory:
#   claude  .claude/skills/aws-modernize/   .claude/rules/aws-modernize.md
#   codex   .agents/skills/aws-modernize/   a marked block in AGENTS.md
#   kiro    .kiro/skills/aws-modernize/     .kiro/steering/aws-modernize.md
# With --global only the skill directory is written, under the home directory.
set -eu

SKILL="aws-modernize"
REPO="${AWS_MODERNIZE_REPO:-aws-samples/sample-ai-driven-modernization-with-kiro}"
MANIFEST=".install-manifest"
BACKUP_DIR=".aws-modernize-backup"
BEGIN_MARK="<!-- BEGIN aws-modernize -->"
END_MARK="<!-- END aws-modernize -->"
BLOCK_NOTE="<!-- Managed by the aws-modernize installer. Changes inside this block are overwritten on update. -->"

usage() {
  cat <<'EOF'
Usage: install.sh --harness <list> [options]

  --harness <list>   Comma-separated: claude, codex, kiro, or all
  --project <dir>    Project directory to install into (default: current directory)
  --global           Install the skill under the home directory, for all projects
  --mcp              Also register the optional MCP servers (with --uninstall: remove them)
  --uninstall        Remove what this installer installed for the given harnesses
  --doctor           Check an installation (all harnesses unless --harness is given)
  --version <x.y.z>  Install this release instead of the latest one
  --from <dir>       Install from a directory that holds the release files (offline)
  -h, --help         Show this help

Environment:
  AWS_MODERNIZE_REPO              GitHub owner/repo that publishes the releases
  AWS_MODERNIZE_RELEASE_BASE_URL  URL of a directory that holds the release files
EOF
}

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'error: %s\n\n' "$*" >&2; usage >&2; exit 2; }

# ---------------------------------------------------------------- arguments

HARNESS_ARG=""
PROJECT=""
GLOBAL=0
MCP=0
ACTION="install"
VERSION=""
FROM=""

while [ $# -gt 0 ]; do
  case "$1" in
    --harness) [ $# -ge 2 ] || usage_error "--harness needs a value"; HARNESS_ARG="$2"; shift 2 ;;
    --harness=*) HARNESS_ARG="${1#*=}"; shift ;;
    --project) [ $# -ge 2 ] || usage_error "--project needs a value"; PROJECT="$2"; shift 2 ;;
    --project=*) PROJECT="${1#*=}"; shift ;;
    --version) [ $# -ge 2 ] || usage_error "--version needs a value"; VERSION="$2"; shift 2 ;;
    --version=*) VERSION="${1#*=}"; shift ;;
    --from) [ $# -ge 2 ] || usage_error "--from needs a value"; FROM="$2"; shift 2 ;;
    --from=*) FROM="${1#*=}"; shift ;;
    --global) GLOBAL=1; shift ;;
    --mcp) MCP=1; shift ;;
    --uninstall) ACTION="uninstall"; shift ;;
    --doctor) ACTION="doctor"; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage_error "unknown option: $1" ;;
  esac
done

HARNESSES=""
add_harness() {
  case " $HARNESSES " in
    *" $1 "*) ;;
    *) HARNESSES="$HARNESSES $1" ;;
  esac
}
for h in $(printf '%s' "$HARNESS_ARG" | tr ',' ' '); do
  case "$h" in
    claude | codex | kiro) add_harness "$h" ;;
    all) add_harness claude; add_harness codex; add_harness kiro ;;
    *) usage_error "unknown harness: $h (use claude, codex, kiro or all)" ;;
  esac
done

if [ -z "$HARNESSES" ]; then
  if [ "$ACTION" = "doctor" ]; then
    HARNESSES=" claude codex kiro"
    DOCTOR_ALL=1
  else
    usage_error "--harness is required"
  fi
else
  DOCTOR_ALL=0
fi

case "$VERSION" in
  "" | [0-9]*.[0-9]*.[0-9]*) ;;
  *) usage_error "--version must look like 1.2.3" ;;
esac

if [ "$GLOBAL" -eq 1 ]; then
  [ -z "$PROJECT" ] || usage_error "--global and --project cannot be used together"
  [ -n "${HOME:-}" ] && [ -d "$HOME" ] || die "HOME is not set to a directory"
  ROOT=$(cd "$HOME" && pwd -P)
  SCOPE="global"
else
  [ -d "${PROJECT:-.}" ] || die "project directory not found: $PROJECT"
  ROOT=$(cd "${PROJECT:-.}" && pwd -P)
  SCOPE="project"
  if [ -n "${HOME:-}" ] && [ -d "$HOME" ] && [ "$ROOT" = "$(cd "$HOME" && pwd -P)" ]; then
    die "the project directory is your home directory. Use --global to install for all projects, or pass --project <dir>."
  fi
fi

if command -v sha256sum >/dev/null 2>&1; then
  SHA_CMD="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
  SHA_CMD="shasum -a 256"
else
  die "sha256sum or shasum is required"
fi
# SHA_CMD is split into command and options on purpose.
# shellcheck disable=SC2086
sha256_of() { $SHA_CMD "$1" | awk '{print $1}'; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
STAMP=$(date +%Y%m%d-%H%M%S)
FAILED=0

# ------------------------------------------------------------------- paths

skill_dir() {
  case "$1" in
    claude) printf '%s\n' "$ROOT/.claude/skills/$SKILL" ;;
    codex) printf '%s\n' "$ROOT/.agents/skills/$SKILL" ;;
    kiro) printf '%s\n' "$ROOT/.kiro/skills/$SKILL" ;;
  esac
}

# Always-on rules file. Codex has none: its rules are a block in AGENTS.md.
rules_file() {
  case "$1" in
    claude) printf '%s\n' "$ROOT/.claude/rules/$SKILL.md" ;;
    kiro) printf '%s\n' "$ROOT/.kiro/steering/$SKILL.md" ;;
    codex) printf '\n' ;;
  esac
}

product_name() {
  case "$1" in
    claude) printf 'Claude Code' ;;
    codex) printf 'Codex CLI' ;;
    kiro) printf 'Kiro CLI' ;;
  esac
}

cli_name() {
  case "$1" in
    claude) printf 'claude' ;;
    codex) printf 'codex' ;;
    kiro) printf 'kiro-cli' ;;
  esac
}

invoke_hint() {
  case "$1" in
    claude) printf 'run claude, then type /%s' "$SKILL" ;;
    codex) printf 'run codex, then type $%s' "$SKILL" ;;
    kiro) printf 'run kiro-cli, then type /%s' "$SKILL" ;;
  esac
}

# ---------------------------------------------------------------- manifest

# "<sha256>  <relative path>" for every file in a directory, except the manifest and
# the metadata files that macOS and Windows file browsers create.
# One hashing process for the whole directory. Its "<sha256>  ./path" (or " *./path") lines
# are rewritten to "<sha256>  path".
# shellcheck disable=SC2086
manifest_body() (
  cd "$1" || exit 1
  find . -type f ! -name "$MANIFEST" ! -name .DS_Store ! -name Thumbs.db ! -name desktop.ini -exec $SHA_CMD {} + |
    sed 's/^\([0-9a-f]*\) [ *]\.\//\1  /' | LC_ALL=C sort -k 2
)

manifest_entries() { grep -E '^[0-9a-f]{64}  ' "$1" | LC_ALL=C sort; }
manifest_get() { sed -n "s/^$2=//p" "$1" | head -n 1; }

write_manifest() { # <dir> <harness> <version> <rules sha256 or empty>
  {
    printf '# aws-modernize install manifest. Written by the installer. Do not edit.\n'
    printf 'version=%s\n' "$3"
    printf 'harness=%s\n' "$2"
    printf 'scope=%s\n' "$SCOPE"
    if [ -n "$4" ]; then printf 'rules_sha256=%s\n' "$4"; fi
    manifest_body "$1"
  } >"$1/$MANIFEST"
}

# True when every file still matches what the installer wrote and nothing was added.
is_unmodified() {
  [ -f "$1/$MANIFEST" ] || return 1
  manifest_entries "$1/$MANIFEST" >"$TMP/manifest.expected" || true
  manifest_body "$1" | LC_ALL=C sort >"$TMP/manifest.actual"
  cmp -s "$TMP/manifest.expected" "$TMP/manifest.actual"
}

# Paths that differ between the manifest and the directory (needs is_unmodified to have run).
changed_paths() {
  LC_ALL=C comm -3 "$TMP/manifest.expected" "$TMP/manifest.actual" |
    sed -e 's/^[[:space:]]*//' -e 's/^[0-9a-f]*  //' | LC_ALL=C sort -u
}

backup() { # <path> <harness>
  bdir="$ROOT/$BACKUP_DIR/$STAMP-$2"
  mkdir -p "$bdir"
  cp -R "$1" "$bdir/"
  say "  kept a copy of your modified $(basename "$1") in $bdir"
}

# ------------------------------------------------------------ AGENTS.md block

count_line() { awk -v m="$2" '{ sub(/\r$/, "") } $0 == m { n++ } END { print n + 0 }' "$1"; }
line_number() { awk -v m="$2" '{ sub(/\r$/, "") } $0 == m { print NR; exit }' "$1"; }

# absent | present | damaged
block_state() {
  if [ ! -f "$1" ]; then
    printf 'absent\n'
    return 0
  fi
  b=$(count_line "$1" "$BEGIN_MARK")
  e=$(count_line "$1" "$END_MARK")
  if [ "$b" -eq 0 ] && [ "$e" -eq 0 ]; then
    printf 'absent\n'
  elif [ "$b" -eq 1 ] && [ "$e" -eq 1 ] &&
    [ "$(line_number "$1" "$BEGIN_MARK")" -lt "$(line_number "$1" "$END_MARK")" ]; then
    printf 'present\n'
  else
    printf 'damaged\n'
  fi
}

print_block() {
  printf '%s\n%s\n' "$BEGIN_MARK" "$BLOCK_NOTE"
  cat "$SRC/harness/rules.md"
  printf '%s\n' "$END_MARK"
}

block_install() { # <file>
  case "$(block_state "$1")" in
    damaged)
      warn "$1 has damaged aws-modernize markers. Fix or remove the '$BEGIN_MARK' and '$END_MARK' lines, then run the installer again."
      return 1
      ;;
    absent)
      if [ -s "$1" ]; then
        if [ "$(tail -c 1 "$1" | wc -l)" -eq 0 ]; then printf '\n' >>"$1"; fi
        printf '\n' >>"$1"
      fi
      print_block >>"$1"
      ;;
    present)
      print_block >"$TMP/block"
      awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v blockfile="$TMP/block" '
        { line = $0; sub(/\r$/, "", line) }
        line == b { while ((getline l < blockfile) > 0) print l; skip = 1; next }
        line == e { skip = 0; next }
        !skip { print }
      ' "$1" >"$TMP/agents.new"
      cat "$TMP/agents.new" >"$1"
      ;;
  esac
}

block_remove() { # <file>
  case "$(block_state "$1")" in
    absent) return 0 ;;
    damaged)
      warn "$1 has damaged aws-modernize markers. Remove the block by hand."
      return 1
      ;;
  esac
  # Drops the block and the one blank line the installer put in front of it.
  awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
    { line = $0; sub(/\r$/, "", line) }
    line == b { if (have && prev ~ /^\r?$/) have = 0; skip = 1; next }
    line == e { skip = 0; next }
    skip { next }
    { if (have) print prev; prev = $0; have = 1 }
    END { if (have) print prev }
  ' "$1" >"$TMP/agents.new"
  if grep -q '[^[:space:]]' "$TMP/agents.new"; then
    cat "$TMP/agents.new" >"$1"
  else
    rm -f "$1"
  fi
}

# --------------------------------------------------------------------- source

download() { # <url> <output file>
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$1" -o "$2" || die "download failed: $1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q "$1" -O "$2" || die "download failed: $1"
  else
    die "curl or wget is required"
  fi
}

# Sets SRC to a directory that holds VERSION, skills/ and harness/.
resolve_source() {
  script_dir=""
  case "$0" in
    */*) script_dir=$(cd "$(dirname "$0")" && pwd -P) ;;
    *) if [ -f "$0" ]; then script_dir=$(pwd -P); fi ;;
  esac

  if [ -n "$FROM" ]; then
    [ -d "$FROM" ] || die "--from directory not found: $FROM"
    cp "$FROM/checksums.txt" "$TMP/checksums.txt" 2>/dev/null || die "$FROM has no checksums.txt"
    cp "$FROM/$SKILL.tar.gz" "$TMP/$SKILL.tar.gz" 2>/dev/null || die "$FROM has no $SKILL.tar.gz"
  elif [ -n "$script_dir" ] && [ -f "$script_dir/skills/$SKILL/SKILL.md" ] && [ -f "$script_dir/harness/rules.md" ]; then
    [ -z "$VERSION" ] || usage_error "--version cannot be used when installing from a clone"
    SRC="$script_dir"
    return 0
  else
    if [ -n "${AWS_MODERNIZE_RELEASE_BASE_URL:-}" ]; then
      base=${AWS_MODERNIZE_RELEASE_BASE_URL%/}
    elif [ -n "$VERSION" ]; then
      base="https://github.com/$REPO/releases/download/v$VERSION"
    else
      base="https://github.com/$REPO/releases/latest/download"
    fi
    download "$base/checksums.txt" "$TMP/checksums.txt"
    download "$base/$SKILL.tar.gz" "$TMP/$SKILL.tar.gz"
  fi

  expected=$(awk -v f="$SKILL.tar.gz" '$2 == f { print $1 }' "$TMP/checksums.txt")
  [ -n "$expected" ] || die "checksums.txt has no entry for $SKILL.tar.gz"
  actual=$(sha256_of "$TMP/$SKILL.tar.gz")
  [ "$expected" = "$actual" ] || die "checksum mismatch for $SKILL.tar.gz (expected $expected, got $actual). Nothing was installed."
  mkdir -p "$TMP/src"
  tar -xzf "$TMP/$SKILL.tar.gz" -C "$TMP/src" || die "could not extract $SKILL.tar.gz"
  SRC="$TMP/src/$SKILL"
  [ -f "$SRC/skills/$SKILL/SKILL.md" ] && [ -f "$SRC/harness/rules.md" ] || die "the release archive is incomplete"
  if [ -n "$VERSION" ] && [ "$(cat "$SRC/VERSION")" != "$VERSION" ]; then
    die "asked for version $VERSION but the archive holds $(cat "$SRC/VERSION")"
  fi
}

# ------------------------------------------------------------------------ MCP

mcp_scope_note() {
  if [ "$1" = "codex" ] && [ "$SCOPE" = "project" ]; then
    say "  note: Codex CLI keeps MCP servers in your user configuration, so they apply to all projects"
  fi
}

# Runs "$1 <harness> <name> <command> <args> <env>" for every server in the catalogue.
mcp_each() {
  while IFS='|' read -r name cmd args env; do
    case "$name" in '' | '#'*) continue ;; esac
    "$1" "$2" "$name" "$cmd" "$args" "$env" </dev/null
  done <"$SRC/harness/mcp-servers.txt"
}

# args and env are split on spaces on purpose. Called by name through mcp_each.
# shellcheck disable=SC2086,SC2329
mcp_add_one() { # <harness> <name> <command> <args> <env>
  set +e
  case "$1" in
    claude)
      scope=project
      [ "$SCOPE" = "global" ] && scope=user
      envflags=""
      for kv in $5; do envflags="$envflags -e $kv"; done
      out=$(cd "$ROOT" && claude mcp add -s "$scope" "$2" $envflags -- "$3" $4 2>&1)
      rc=$?
      ;;
    kiro)
      scope=workspace
      [ "$SCOPE" = "global" ] && scope=global
      flags=""
      for a in $4; do flags="$flags --args=$a"; done
      for kv in $5; do flags="$flags --env $kv"; done
      out=$(cd "$ROOT" && kiro-cli mcp add --name "$2" --scope "$scope" --command "$3" $flags 2>&1)
      rc=$?
      ;;
    codex)
      if codex mcp get "$2" >/dev/null 2>&1; then
        out="already exists"
        rc=1
      else
        envflags=""
        for kv in $5; do envflags="$envflags --env $kv"; done
        out=$(codex mcp add "$2" $envflags -- "$3" $4 2>&1)
        rc=$?
      fi
      ;;
  esac
  set -e
  if [ "$rc" -eq 0 ]; then
    say "  MCP server $2: registered"
  elif printf '%s' "$out" | grep -qi 'already exists'; then
    say "  MCP server $2: already registered, left as it is"
  else
    warn "MCP server $2 was not registered for $(product_name "$1"): $out"
    FAILED=1
  fi
}

# shellcheck disable=SC2329
mcp_remove_one() { # <harness> <name> ...
  set +e
  case "$1" in
    claude)
      scope=project
      [ "$SCOPE" = "global" ] && scope=user
      (cd "$ROOT" && claude mcp remove -s "$scope" "$2") >/dev/null 2>&1
      ;;
    kiro)
      scope=workspace
      [ "$SCOPE" = "global" ] && scope=global
      (cd "$ROOT" && kiro-cli mcp remove --name "$2" --scope "$scope") >/dev/null 2>&1
      ;;
    codex) codex mcp remove "$2" >/dev/null 2>&1 ;;
  esac
  set -e
  say "  MCP server $2: removed if it was registered"
}

mcp_run() { # <harness> <mcp_add_one|mcp_remove_one>
  if ! command -v "$(cli_name "$1")" >/dev/null 2>&1; then
    warn "$(cli_name "$1") is not on PATH, so MCP servers were not changed for $(product_name "$1")"
    return 0
  fi
  mcp_scope_note "$1"
  mcp_each "$2" "$1"
}

# -------------------------------------------------------------------- install

install_harness() { # <harness>
  h=$1
  dst=$(skill_dir "$h")
  rules=$(rules_file "$h")
  say "$(product_name "$h"):"

  prev_rules_sha=""
  if [ -f "$dst/$MANIFEST" ]; then prev_rules_sha=$(manifest_get "$dst/$MANIFEST" rules_sha256); fi

  if [ "$SCOPE" = "project" ] && [ "$h" = "codex" ] && [ "$(block_state "$ROOT/AGENTS.md")" = "damaged" ]; then
    block_install "$ROOT/AGENTS.md" || true
    FAILED=1
    return 0
  fi

  rules_sha=""
  if [ "$SCOPE" = "project" ] && [ -n "$rules" ]; then rules_sha=$(sha256_of "$SRC/harness/rules.md"); fi

  mkdir -p "$(dirname "$dst")"
  stage="$(dirname "$dst")/.$SKILL.staging.$$"
  rm -rf "$stage"
  cp -R "$SRC/skills/$SKILL" "$stage"
  find "$stage" -type f \( -name .DS_Store -o -name Thumbs.db -o -name desktop.ini \) -exec rm -f {} +
  write_manifest "$stage" "$h" "$SRC_VERSION" "$rules_sha"
  if [ -e "$dst" ]; then
    if ! is_unmodified "$dst"; then backup "$dst" "$h"; fi
    rm -rf "$dst"
  fi
  mv "$stage" "$dst"
  say "  skill: ${dst#"$ROOT"/}"

  if [ "$SCOPE" = "project" ]; then
    if [ -n "$rules" ]; then
      if [ -f "$rules" ] && ! cmp -s "$rules" "$SRC/harness/rules.md" &&
        [ "$(sha256_of "$rules")" != "$prev_rules_sha" ]; then
        backup "$rules" "$h"
      fi
      mkdir -p "$(dirname "$rules")"
      cp "$SRC/harness/rules.md" "$rules"
      say "  rules: ${rules#"$ROOT"/}"
    else
      block_install "$ROOT/AGENTS.md"
      say "  rules: AGENTS.md (marked block)"
    fi
  fi

  if [ "$MCP" -eq 1 ]; then mcp_run "$h" mcp_add_one; fi
  say "  start: $(invoke_hint "$h")"
}

# ------------------------------------------------------------------ uninstall

uninstall_harness() { # <harness>
  h=$1
  dst=$(skill_dir "$h")
  rules=$(rules_file "$h")
  say "$(product_name "$h"):"

  prev_rules_sha=""
  if [ -f "$dst/$MANIFEST" ]; then prev_rules_sha=$(manifest_get "$dst/$MANIFEST" rules_sha256); fi

  if [ -e "$dst" ]; then
    if ! is_unmodified "$dst"; then backup "$dst" "$h"; fi
    rm -rf "$dst"
    say "  removed ${dst#"$ROOT"/}"
  else
    say "  skill was not installed"
  fi

  if [ "$SCOPE" = "project" ]; then
    if [ -n "$rules" ]; then
      if [ -f "$rules" ]; then
        if [ "$(sha256_of "$rules")" != "$prev_rules_sha" ] && ! cmp -s "$rules" "$SRC_RULES"; then
          backup "$rules" "$h"
        fi
        rm -f "$rules"
        say "  removed ${rules#"$ROOT"/}"
      fi
    elif [ -f "$ROOT/AGENTS.md" ]; then
      if block_remove "$ROOT/AGENTS.md"; then
        say "  removed the aws-modernize block from AGENTS.md"
      else
        FAILED=1
      fi
    fi
  fi

  # Remove directories the installer may have created, only when they are empty.
  for d in "$(dirname "$dst")" "$(dirname "$(dirname "$dst")")"; do
    rmdir "$d" 2>/dev/null || true
  done
  if [ -n "$rules" ]; then
    rmdir "$(dirname "$rules")" 2>/dev/null || true
    rmdir "$(dirname "$(dirname "$rules")")" 2>/dev/null || true
  fi

  if [ "$MCP" -eq 1 ]; then mcp_run "$h" mcp_remove_one; fi
}

# --------------------------------------------------------------------- doctor

doctor_harness() { # <harness>
  h=$1
  dst=$(skill_dir "$h")
  rules=$(rules_file "$h")

  if [ ! -d "$dst" ]; then
    if [ "$DOCTOR_ALL" -eq 1 ]; then
      say "$(product_name "$h"): skill not installed here"
    else
      say "$(product_name "$h"): FAIL, not installed at ${dst#"$ROOT"/}"
      FAILED=1
    fi
    return 0
  fi
  FOUND=1
  say "$(product_name "$h"):"

  if [ ! -f "$dst/SKILL.md" ]; then
    say "  FAIL  SKILL.md is missing from ${dst#"$ROOT"/}"
    FAILED=1
  elif [ ! -f "$dst/$MANIFEST" ]; then
    say "  FAIL  no install manifest in ${dst#"$ROOT"/} (not installed by this installer). Run the installer again."
    FAILED=1
  elif is_unmodified "$dst"; then
    say "  ok    skill ${dst#"$ROOT"/} (version $(manifest_get "$dst/$MANIFEST" version))"
  else
    say "  FAIL  skill files differ from version $(manifest_get "$dst/$MANIFEST" version). Run the installer again to restore them (your changes are backed up first):"
    changed_paths | head -n 10 | sed 's/^/          /'
    FAILED=1
  fi

  if [ "$SCOPE" = "project" ]; then
    if [ -n "$rules" ]; then
      if [ -f "$rules" ]; then
        say "  ok    rules ${rules#"$ROOT"/}"
      else
        say "  FAIL  rules file ${rules#"$ROOT"/} is missing. Run the installer again."
        FAILED=1
      fi
    else
      case "$(block_state "$ROOT/AGENTS.md")" in
        present) say "  ok    rules block in AGENTS.md" ;;
        absent)
          say "  FAIL  AGENTS.md has no aws-modernize block. Run the installer again."
          FAILED=1
          ;;
        damaged)
          say "  FAIL  AGENTS.md has damaged aws-modernize markers. Fix or remove them, then run the installer again."
          FAILED=1
          ;;
      esac
    fi
  fi

  cli=$(cli_name "$h")
  if command -v "$cli" >/dev/null 2>&1; then
    say "  ok    $cli found: $("$cli" --version 2>/dev/null </dev/null | head -n 1)"
  else
    say "  warn  $cli is not on PATH. Install $(product_name "$h") to use the skill."
  fi
}

# ----------------------------------------------------------------------- main

case "$ACTION" in
  install)
    resolve_source
    SRC_VERSION=$(cat "$SRC/VERSION")
    say "Installing $SKILL $SRC_VERSION ($SCOPE) into $ROOT"
    for h in $HARNESSES; do install_harness "$h"; done
    if [ "$SCOPE" = "global" ]; then
      say "A global install has no always-on rules file. Type the command again to resume after a context reset."
    fi
    ;;
  uninstall)
    # The shipped rules text, when a clone is at hand, tells an unmodified rules file from an edited one.
    SRC_RULES="/dev/null"
    case "$0" in
      */*) if [ -f "$(dirname "$0")/harness/rules.md" ]; then SRC_RULES="$(dirname "$0")/harness/rules.md"; fi ;;
    esac
    if [ "$MCP" -eq 1 ]; then resolve_source; fi
    say "Removing $SKILL ($SCOPE) from $ROOT"
    for h in $HARNESSES; do uninstall_harness "$h"; done
    ;;
  doctor)
    FOUND=0
    say "Checking $SKILL ($SCOPE) in $ROOT"
    for h in $HARNESSES; do doctor_harness "$h"; done
    if [ "$FOUND" -eq 0 ] && [ "$DOCTOR_ALL" -eq 1 ]; then
      say "Nothing is installed here."
      FAILED=1
    fi
    ;;
esac

if [ "$FAILED" -ne 0 ]; then
  [ "$ACTION" = "doctor" ] || say "Finished with problems. See the messages above."
  exit 1
fi
[ "$ACTION" = "doctor" ] && say "No problems found."
exit 0
