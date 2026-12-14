#!/bin/sh
# Static checks for skills/aws-modernize. Needs no network and no agent CLI.
#   tests/validate-skill.sh
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd -P)
SKILL="aws-modernize"
DIR="$ROOT/skills/$SKILL"
FAIL=0
PASS=0

ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; if [ $# -gt 1 ]; then printf '%s\n' "$2" | sed 's/^/       /'; fi; }

cd "$DIR"

# 1. Frontmatter: only name and description, name equals the directory name.
front=$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 { print }' SKILL.md)
keys=$(printf '%s\n' "$front" | sed -n 's/^\([A-Za-z_-]*\):.*/\1/p' | tr '\n' ' ')
if [ "$keys" = "name description " ]; then ok "frontmatter has exactly name and description"; else bad "frontmatter keys are: $keys"; fi

name=$(printf '%s\n' "$front" | sed -n 's/^name: *//p')
if [ "$name" = "$SKILL" ]; then ok "name matches the directory name"; else bad "name is '$name', expected '$SKILL'"; fi

desc=$(printf '%s\n' "$front" | sed -n 's/^description: *//p')
len=$(printf '%s' "$desc" | wc -c | tr -d ' ')
if [ "$len" -ge 1 ] && [ "$len" -le 1024 ]; then ok "description length is $len (limit 1024)"; else bad "description length is $len"; fi

# 2. SKILL.md stays under 500 lines.
lines=$(wc -l <SKILL.md | tr -d ' ')
if [ "$lines" -lt 500 ]; then ok "SKILL.md has $lines lines (limit 500)"; else bad "SKILL.md has $lines lines"; fi

# 3. Every skill-relative path named in the skill exists. Paths inside the separate
#    aws-diagram-design skill are not ours to check.
missing=$(
  grep -rhoE '[A-Za-z0-9._/-]*(stages|guides|references|templates|examples)/[A-Za-z0-9._/-]+\.md' --include='*.md' . |
    grep -v '^aws-diagram-design/' | sed 's#^\./##' | LC_ALL=C sort -u |
    while IFS= read -r p; do [ -f "$p" ] || printf '%s\n' "$p"; done
)
if [ -z "$missing" ]; then ok "all referenced skill files exist"; else bad "referenced files that do not exist" "$missing"; fi

# 4. SKILL.md routes to every stage file, guide and reference.
unrouted=$(
  find stages guides references -type f -name '*.md' | LC_ALL=C sort |
    while IFS= read -r p; do grep -qF "$(basename "$p")" SKILL.md || printf '%s\n' "$p"; done
)
if [ -z "$unrouted" ]; then ok "SKILL.md names every stage, guide and reference file"; else bad "files SKILL.md never names" "$unrouted"; fi

# 5. The skill is harness-neutral: no assistant names, directories, tool names or commands.
hits=$(grep -rnE '\.kiro|[Kk]iro|\.claude|[Cc]laude|[Cc]odex|\.agents/|fs_read|fs_write|execute_bash|use_aws|/agent swap|/todo ' --include='*.md' . || true)
if [ -z "$hits" ]; then ok "no assistant-specific names in the skill"; else bad "assistant-specific text found" "$hits"; fi

# 6. No leftovers from the old layout or the old five-stage numbering.
stale=$(grep -rnE 'prompts/|make-task-lists/move.*3-|3-make-task-lists|pre-execution-validation-report|steering|Stage 5 \(Execution\)|Stage 4 \(Validation\)|Stage 3 \(Planning\)' --include='*.md' . || true)
if [ -z "$stale" ]; then ok "no stale paths or stage numbers"; else bad "stale text found" "$stale"; fi

# 7. Reference files carry no skill frontmatter of their own.
fm=$(for f in references/*.md guides/*.md; do [ "$(head -n 1 "$f")" = "---" ] && printf '%s\n' "$f"; done || true)
if [ -z "$fm" ]; then ok "guides and references have no frontmatter"; else bad "files with frontmatter" "$fm"; fi

# 8. Stage 5 report names agree between SKILL.md and the stage prompts.
for r in automatic-validation-report.md risk-analysis-report.md; do
  if grep -q "outputs/validation/$r" SKILL.md && grep -rq "outputs/validation/$r" stages/5-pre-execution-validation; then
    ok "Stage 5 report $r is named in SKILL.md and in the stage prompts"
  else
    bad "Stage 5 report $r is not named in both places"
  fi
done

# 9. Stage 4 prompts take the approved architecture as input.
for f in stages/4-make-task-lists/move-to-*-prompt.md; do
  if grep -q 'outputs/architecture/to-be-architecture.md' "$f"; then ok "$(basename "$f") reads the approved architecture"; else bad "$(basename "$f") does not read the approved architecture"; fi
done

# 10. The always-on rules and the MCP catalogue are well formed.
if [ -s "$ROOT/harness/rules.md" ] && [ "$(tail -c 1 "$ROOT/harness/rules.md" | wc -l | tr -d ' ')" -eq 1 ]; then ok "harness/rules.md ends with a newline"; else bad "harness/rules.md is empty or lacks a final newline"; fi
badrows=$(grep -vE '^(#|$)' "$ROOT/harness/mcp-servers.txt" | grep -vE '^[A-Za-z0-9_-]+\|[^| ]+\|[^|]*\|[^|]*$' || true)
if [ -z "$badrows" ]; then ok "harness/mcp-servers.txt rows are well formed"; else bad "malformed MCP rows" "$badrows"; fi
writes=$(grep -vE '^#' "$ROOT/harness/mcp-servers.txt" | grep -E -- '--allow-write|--allow-sensitive-data-access|ALLOW_WRITE=true|ALLOW_SENSITIVE_DATA=true' || true)
if [ -z "$writes" ]; then ok "no MCP server starts with write access"; else bad "MCP servers with write access" "$writes"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
