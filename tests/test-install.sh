#!/bin/sh
# Tests install.sh against temporary directories. Needs no network and no agent CLI:
# the claude, codex and kiro-cli commands are replaced by recording stand-ins.
#   tests/test-install.sh
set -eu

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
INSTALL="$REPO/install.sh"
SKILL="aws-modernize"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)

export HOME="$T/home"
mkdir -p "$HOME"
unset AWS_MODERNIZE_REPO AWS_MODERNIZE_RELEASE_BASE_URL 2>/dev/null || true

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
check() { # <description> <command...>
  desc=$1
  shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}
check_not() {
  desc=$1
  shift
  if "$@" >/dev/null 2>&1; then bad "$desc"; else ok "$desc"; fi
}
exit_code() { # <expected> <description> <command...>
  want=$1
  desc=$2
  shift 2
  set +e
  "$@" >"$T/last.out" 2>&1
  got=$?
  set -e
  if [ "$got" -eq "$want" ]; then ok "$desc (exit $got)"; else bad "$desc (exit $got, expected $want)"; sed 's/^/       /' "$T/last.out"; fi
}
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'; else shasum -a 256 "$1" | awk '{print $1}'; fi; }
tree_sum() { (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$(sha "$f")" "$f"; done); }
same_tree() { diff -r -x .DS_Store "$1" "$2" >/dev/null 2>&1; }
count() { grep -c -- "$2" "$1" 2>/dev/null || true; }

# Stand-ins for the three CLIs. They record every call and never touch real configuration.
BIN="$T/bin"
mkdir -p "$BIN"
LOG="$T/cli.log"
: >"$LOG"
for cli in claude codex kiro-cli; do
  cat >"$BIN/$cli" <<EOF
#!/bin/sh
if [ "\$1" = "--version" ]; then echo "$cli 0.0.0-test"; exit 0; fi
printf '%s|%s|%s\n' "$cli" "\$(pwd -P)" "\$*" >>"$LOG"
if [ "\${FAKE_EXISTS:-0}" = 1 ] && [ "\$1 \$2" = "mcp add" ]; then echo "MCP server already exists"; exit 1; fi
if [ "\${FAKE_BROKEN:-0}" = 1 ] && [ "\$1 \$2" = "mcp add" ]; then echo "boom"; exit 3; fi
if [ "$cli" = codex ] && [ "\$1 \$2" = "mcp get" ]; then exit 1; fi
exit 0
EOF
  chmod +x "$BIN/$cli"
done
OLDPATH=$PATH
PATH="$BIN:$PATH"
export PATH

# --------------------------------------------------------- 1. project install
P="$T/my project"
mkdir -p "$P"
exit_code 0 "install all harnesses into a project (path with a space)" sh "$INSTALL" --harness all --project "$P"

for d in .claude/skills .agents/skills .kiro/skills; do
  check "$d/$SKILL/SKILL.md installed" test -f "$P/$d/$SKILL/SKILL.md"
  check "$d/$SKILL has a manifest" test -f "$P/$d/$SKILL/.install-manifest"
  rm -rf "$T/cmp"
  cp -R "$P/$d/$SKILL" "$T/cmp"
  rm -f "$T/cmp/.install-manifest"
  check "$d/$SKILL equals the source skill" same_tree "$T/cmp" "$REPO/skills/$SKILL"
done
check "manifest records the version" grep -qx "version=$(cat "$REPO/VERSION")" "$P/.claude/skills/$SKILL/.install-manifest"
check "claude rules file equals harness/rules.md" cmp -s "$P/.claude/rules/$SKILL.md" "$REPO/harness/rules.md"
check "kiro steering file equals harness/rules.md" cmp -s "$P/.kiro/steering/$SKILL.md" "$REPO/harness/rules.md"
check "AGENTS.md has the block" grep -q 'BEGIN aws-modernize' "$P/AGENTS.md"
check "AGENTS.md block holds the rules text" grep -qF 'Do not skip a sub-step of a stage' "$P/AGENTS.md"
check_not "no backup directory after a first install" test -e "$P/.aws-modernize-backup"
exit_code 0 "doctor passes after install" sh "$INSTALL" --doctor --project "$P"
check "doctor reports the CLI version" grep -q 'claude found: claude 0.0.0-test' "$T/last.out"
check "install without --mcp ran no CLI command" test ! -s "$LOG"

# A file browser's metadata file is not a user change.
printf 'x' >"$P/.claude/skills/$SKILL/.DS_Store"
exit_code 0 "doctor ignores .DS_Store in the skill directory" sh "$INSTALL" --doctor --project "$P"
sh "$INSTALL" --harness claude --project "$P" >/dev/null
check_not ".DS_Store does not cause a backup" test -e "$P/.aws-modernize-backup"

# ------------------------------------------------------------ 2. idempotence
tree_sum "$P" >"$T/before.sum"
exit_code 0 "second install succeeds" sh "$INSTALL" --harness all --project "$P"
tree_sum "$P" >"$T/after.sum"
check "second install changes no file" cmp -s "$T/before.sum" "$T/after.sum"
check "block appears once after reinstall" test "$(count "$P/AGENTS.md" 'BEGIN aws-modernize')" -eq 1

# ----------------------------------------------- 3. user changes are kept safe
printf 'my note\n' >>"$P/.claude/skills/$SKILL/SKILL.md"
printf 'extra\n' >"$P/.kiro/skills/$SKILL/my-own-file.md"
printf 'my rule\n' >>"$P/.claude/rules/$SKILL.md"
exit_code 1 "doctor fails when skill files were changed" sh "$INSTALL" --doctor --project "$P"
check "doctor names the changed file" grep -q 'SKILL.md' "$T/last.out"
check "doctor names the added file" grep -q 'my-own-file.md' "$T/last.out"
exit_code 0 "reinstall over modified files succeeds" sh "$INSTALL" --harness all --project "$P"
check "modified SKILL.md was backed up" sh -c "grep -rq 'my note' '$P/.aws-modernize-backup'"
check "added file was backed up" sh -c "find '$P/.aws-modernize-backup' -name my-own-file.md | grep -q ."
check "modified rules file was backed up" sh -c "grep -rq 'my rule' '$P/.aws-modernize-backup'"
check "installed SKILL.md restored" cmp -s "$P/.claude/skills/$SKILL/SKILL.md" "$REPO/skills/$SKILL/SKILL.md"
check_not "added file removed from the skill directory" test -e "$P/.kiro/skills/$SKILL/my-own-file.md"
check_not "backup holds no discoverable skill directory" sh -c "ls -d '$P'/.claude/skills/*backup* '$P'/.agents/skills/*backup* '$P'/.kiro/skills/*backup*"
exit_code 0 "doctor passes again" sh "$INSTALL" --doctor --project "$P"

# ---------------------------------------------- 4. AGENTS.md keeps user content
A="$T/agents"
mkdir -p "$A"
printf '# My project\n\nUse tabs.\n' >"$A/AGENTS.md"
cp "$A/AGENTS.md" "$T/agents.orig"
exit_code 0 "install codex beside an existing AGENTS.md" sh "$INSTALL" --harness codex --project "$A"
check "user text still starts AGENTS.md" sh -c "head -n 3 '$A/AGENTS.md' | cmp -s - '$T/agents.orig'"
printf '\nMore of my text.\n' >>"$A/AGENTS.md"
exit_code 0 "reinstall with user text after the block" sh "$INSTALL" --harness codex --project "$A"
check "text after the block survives" grep -qx 'More of my text.' "$A/AGENTS.md"
check "block appears once" test "$(count "$A/AGENTS.md" 'BEGIN aws-modernize')" -eq 1
exit_code 0 "uninstall codex" sh "$INSTALL" --uninstall --harness codex --project "$A"
printf '# My project\n\nUse tabs.\n\nMore of my text.\n' >"$T/agents.expected"
check "uninstall leaves exactly the user text" cmp -s "$A/AGENTS.md" "$T/agents.expected"
check_not "uninstall removed .agents" test -e "$A/.agents"

B="$T/agents-nonl"
mkdir -p "$B"
printf 'no newline at end' >"$B/AGENTS.md"
exit_code 0 "install beside AGENTS.md without a final newline" sh "$INSTALL" --harness codex --project "$B"
check "first line unchanged" test "$(head -n 1 "$B/AGENTS.md")" = "no newline at end"
exit_code 0 "uninstall" sh "$INSTALL" --uninstall --harness codex --project "$B"
check "user line survives uninstall" test "$(cat "$B/AGENTS.md")" = "no newline at end"

C="$T/agents-new"
mkdir -p "$C"
sh "$INSTALL" --harness codex --project "$C" >/dev/null
sh "$INSTALL" --uninstall --harness codex --project "$C" >/dev/null
check_not "AGENTS.md created by the installer is removed on uninstall" test -e "$C/AGENTS.md"

D="$T/agents-damaged"
mkdir -p "$D"
printf 'text\n<!-- BEGIN aws-modernize -->\nhalf a block\n' >"$D/AGENTS.md"
cp "$D/AGENTS.md" "$T/damaged.orig"
exit_code 1 "damaged markers stop the codex install" sh "$INSTALL" --harness codex --project "$D"
check "damaged AGENTS.md is left untouched" cmp -s "$D/AGENTS.md" "$T/damaged.orig"
check_not "no skill installed beside damaged markers" test -e "$D/.agents/skills/$SKILL"

E="$T/agents-crlf"
mkdir -p "$E"
printf 'line one\r\nline two\r\n' >"$E/AGENTS.md"
sh "$INSTALL" --harness codex --project "$E" >/dev/null
sh "$INSTALL" --harness codex --project "$E" >/dev/null
check "CRLF file: block appears once after reinstall" test "$(count "$E/AGENTS.md" 'BEGIN aws-modernize')" -eq 1
sh "$INSTALL" --uninstall --harness codex --project "$E" >/dev/null
printf 'line one\r\nline two\r\n' >"$T/crlf.expected"
check "CRLF file: uninstall restores the user text" cmp -s "$E/AGENTS.md" "$T/crlf.expected"

# ---------------------------------------------------------------- 5. uninstall
mkdir -p "$P/.claude/skills/other-skill"
printf 'x\n' >"$P/.claude/skills/other-skill/SKILL.md"
printf '{}\n' >"$P/.claude/settings.json"
exit_code 0 "uninstall all harnesses" sh "$INSTALL" --uninstall --harness all --project "$P"
for d in .claude/skills/$SKILL .agents .kiro .claude/rules; do
  check_not "$d removed" test -e "$P/$d"
done
check_not "AGENTS.md removed (it held only the block)" test -e "$P/AGENTS.md"
check "another skill is left alone" test -f "$P/.claude/skills/other-skill/SKILL.md"
check "the user's settings.json is left alone" test -f "$P/.claude/settings.json"
exit_code 1 "doctor reports nothing installed" sh "$INSTALL" --doctor --project "$P"
exit_code 0 "uninstall when nothing is installed" sh "$INSTALL" --uninstall --harness all --project "$P"

# ------------------------------------------------------------------ 6. global
exit_code 0 "global install" sh "$INSTALL" --harness all --global
for d in .claude/skills .agents/skills .kiro/skills; do
  check "global $d/$SKILL installed" test -f "$HOME/$d/$SKILL/SKILL.md"
done
check_not "global install writes no rules file" test -e "$HOME/.claude/rules"
check_not "global install writes no steering file" test -e "$HOME/.kiro/steering"
check_not "global install writes no AGENTS.md" test -e "$HOME/AGENTS.md"
exit_code 0 "global doctor passes" sh "$INSTALL" --doctor --global
exit_code 0 "global uninstall" sh "$INSTALL" --uninstall --harness all --global
check_not "global skill removed" test -e "$HOME/.claude/skills/$SKILL"

# ------------------------------------------------------------- 7. bad requests
exit_code 2 "missing --harness is a usage error" sh "$INSTALL" --project "$P"
exit_code 2 "unknown harness is a usage error" sh "$INSTALL" --harness cursor --project "$P"
exit_code 2 "--global with --project is a usage error" sh "$INSTALL" --harness claude --global --project "$P"
exit_code 2 "unknown option is a usage error" sh "$INSTALL" --harness claude --frobnicate
exit_code 1 "home directory as project is refused" sh "$INSTALL" --harness claude --project "$HOME"
check_not "nothing written into the home directory" test -e "$HOME/.claude/rules"
exit_code 1 "missing project directory is refused" sh "$INSTALL" --harness claude --project "$T/does-not-exist"
exit_code 1 "doctor for a harness that is not installed fails" sh "$INSTALL" --doctor --harness claude --project "$C"
exit_code 0 "--help succeeds" sh "$INSTALL" --help

# ------------------------------------------------------------- 8. release files
DIST="$T/dist"
exit_code 0 "package-release.sh builds the release files" sh "$REPO/scripts/package-release.sh" "$DIST"
for f in $SKILL.tar.gz $SKILL.zip install.sh install.ps1 checksums.txt; do
  check "release has $f" test -s "$DIST/$f"
done
check "checksums.txt matches the tarball" test "$(awk -v f="$SKILL.tar.gz" '$2 == f {print $1}' "$DIST/checksums.txt")" = "$(sha "$DIST/$SKILL.tar.gz")"
check_not "tarball has no macOS metadata files" sh -c "tar -tzf '$DIST/$SKILL.tar.gz' | grep -E '(^|/)\._|\.DS_Store'"

R="$T/from-release"
mkdir -p "$R" "$T/lonely"
cp "$DIST/install.sh" "$T/lonely/install.sh"
exit_code 0 "released install.sh installs with --from" sh "$T/lonely/install.sh" --harness claude --project "$R" --from "$DIST"
rm -rf "$T/cmp"
cp -R "$R/.claude/skills/$SKILL" "$T/cmp"
rm -f "$T/cmp/.install-manifest"
check "release install equals the source skill" same_tree "$T/cmp" "$REPO/skills/$SKILL"

R2="$T/from-url"
mkdir -p "$R2"
exit_code 0 "piped install.sh downloads from the release URL" sh -c "AWS_MODERNIZE_RELEASE_BASE_URL='file://$DIST' sh -s -- --harness kiro --project '$R2' < '$DIST/install.sh'"
check "piped install wrote the skill" test -f "$R2/.kiro/skills/$SKILL/SKILL.md"
exit_code 0 "--version that matches the archive is accepted" sh -c "AWS_MODERNIZE_RELEASE_BASE_URL='file://$DIST' sh '$T/lonely/install.sh' --harness kiro --project '$R2' --version '$(cat "$REPO/VERSION")'"
exit_code 1 "--version that differs from the archive is refused" sh -c "AWS_MODERNIZE_RELEASE_BASE_URL='file://$DIST' sh '$T/lonely/install.sh' --harness kiro --project '$R2' --version 9.9.9"

BADD="$T/dist-bad"
cp -R "$DIST" "$BADD"
printf 'tampered' >>"$BADD/$SKILL.tar.gz"
R3="$T/from-bad"
mkdir -p "$R3"
exit_code 1 "a tarball that fails its checksum is refused" sh "$T/lonely/install.sh" --harness claude --project "$R3" --from "$BADD"
check "the refusal names the checksum" grep -qi 'checksum mismatch' "$T/last.out"
check_not "nothing installed from the bad tarball" test -e "$R3/.claude"
exit_code 1 "an unreachable release URL fails" sh -c "AWS_MODERNIZE_RELEASE_BASE_URL='file://$T/nowhere' sh '$T/lonely/install.sh' --harness claude --project '$R3'"
check_not "nothing installed after a failed download" test -e "$R3/.claude"

# ---------------------------------------------------------------------- 9. MCP
M="$T/mcp"
mkdir -p "$M"
: >"$LOG"
exit_code 0 "install with --mcp" sh "$INSTALL" --harness all --project "$M" --mcp
servers=$(grep -cvE '^(#|$)' "$REPO/harness/mcp-servers.txt")
check "claude registered every server" test "$(count "$LOG" '^claude|.*|mcp add ')" -eq "$servers"
check "kiro registered every server" test "$(count "$LOG" '^kiro-cli|.*|mcp add ')" -eq "$servers"
check "codex registered every server" test "$(count "$LOG" '^codex|.*|mcp add ')" -eq "$servers"
check "claude: project scope, env and command are passed" grep -qxF "claude|$M|mcp add -s project awslabs-ecs -e FASTMCP_LOG_LEVEL=ERROR -e ALLOW_WRITE=false -e ALLOW_SENSITIVE_DATA=false -- uvx --from awslabs-ecs-mcp-server ecs-mcp-server" "$LOG"
check "claude: server without env" grep -qxF "claude|$M|mcp add -s project playwright -- npx @playwright/mcp@latest" "$LOG"
check "kiro: workspace scope, args and env are passed" grep -qxF "kiro-cli|$M|mcp add --name awslabs-ecs --scope workspace --command uvx --args=--from --args=awslabs-ecs-mcp-server --args=ecs-mcp-server --env FASTMCP_LOG_LEVEL=ERROR --env ALLOW_WRITE=false --env ALLOW_SENSITIVE_DATA=false" "$LOG"
check "codex: env and command are passed" grep -qF "|mcp add awslabs-eks --env FASTMCP_LOG_LEVEL=ERROR -- uvx awslabs.eks-mcp-server@latest" "$LOG"
check_not "no server is registered with write access" grep -qE 'allow-write|allow-sensitive-data-access|ALLOW_WRITE=true' "$LOG"
check "codex scope note is printed" grep -q 'apply to all projects' "$T/last.out"

: >"$LOG"
exit_code 0 "install without --mcp calls no CLI for MCP" sh "$INSTALL" --harness all --project "$M"
check "no mcp command without --mcp" test "$(count "$LOG" '|mcp ')" -eq 0

: >"$LOG"
exit_code 0 "servers that already exist are left alone" env FAKE_EXISTS=1 sh "$INSTALL" --harness claude,kiro --project "$M" --mcp
check "the output says they were left as they are" grep -q 'already registered, left as it is' "$T/last.out"
exit_code 1 "a failing MCP registration is reported" env FAKE_BROKEN=1 sh "$INSTALL" --harness claude --project "$M" --mcp
check "the skill is still installed after an MCP failure" test -f "$M/.claude/skills/$SKILL/SKILL.md"

: >"$LOG"
exit_code 0 "global install with --mcp" sh "$INSTALL" --harness claude,kiro --global --mcp
check "claude uses user scope for a global install" grep -q '^claude|.*|mcp add -s user awslabs-cdk ' "$LOG"
check "kiro uses global scope for a global install" grep -q '^kiro-cli|.*|mcp add --name awslabs-cdk --scope global ' "$LOG"
sh "$INSTALL" --uninstall --harness all --global >/dev/null

: >"$LOG"
exit_code 0 "uninstall with --mcp" sh "$INSTALL" --uninstall --harness all --project "$M" --mcp
check "claude removed every server" test "$(count "$LOG" '^claude|.*|mcp remove -s project ')" -eq "$servers"
check "kiro removed every server" test "$(count "$LOG" '^kiro-cli|.*|mcp remove --name .* --scope workspace')" -eq "$servers"
check "codex removed every server" test "$(count "$LOG" '^codex|.*|mcp remove ')" -eq "$servers"

: >"$LOG"
sh "$INSTALL" --harness all --project "$M" >/dev/null
exit_code 0 "uninstall without --mcp" sh "$INSTALL" --uninstall --harness all --project "$M"
check "uninstall without --mcp removes no server" test "$(count "$LOG" '|mcp ')" -eq 0

PATH=$OLDPATH
export PATH
exit_code 0 "--mcp without the CLIs installs the skill and warns" env PATH="/usr/bin:/bin:/usr/sbin:/sbin" sh "$INSTALL" --harness claude --project "$M" --mcp
check "the warning names the missing CLI" grep -q 'claude is not on PATH' "$T/last.out"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
