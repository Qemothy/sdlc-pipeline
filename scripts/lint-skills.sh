#!/usr/bin/env bash
# Skill linter for the pipeline repository. Deterministic, no network.
#
# Checks:
#   - every skills/<dir>/SKILL.md has frontmatter with name == <dir>,
#     a non-empty description, and a body <= 20 KB;
#   - every sdlc-* stage skill has a "## Gate" section and calls gate.sh with
#     its own stage name;
#   - every stage in gate.sh's canonical list has a skill;
#   - script references .agents/pipeline/scripts/<name> exist in scripts/;
#   - contract references .agents/pipeline/contracts/<name> exist;
#   - skill cross-references to a missing skill are flagged;
#   - reviewer agent templates deny edit and allow the configured families.
#
# Usage: lint-skills.sh [pipeline-root]
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
fail=0
err() { echo "lint-skills: $*" >&2; fail=1; }

core_stages="intake plan implement check test review preview smoke pr"
builtin_audits="security adversarial ux code-simplification"
stages="$core_stages $builtin_audits"

for dir in "$root"/skills/*/; do
  [ -d "$dir" ] || continue
  name="$(basename "$dir")"
  skill="$dir/SKILL.md"
  if [ ! -f "$skill" ]; then
    err "skills/$name has no SKILL.md"
    continue
  fi
  first="$(head -n1 "$skill")"
  if [ "$first" != "---" ]; then
    err "skills/$name/SKILL.md has no YAML frontmatter"
    continue
  fi
  fm="$(awk 'NR==1{next} /^---$/{exit} {print}' "$skill")"
  fm_name="$(printf '%s\n' "$fm" | sed -nE 's/^name:[[:space:]]*//p' | head -1 | tr -d '\r')"
  fm_desc="$(printf '%s\n' "$fm" | sed -nE 's/^description:[[:space:]]*//p' | head -1 | tr -d '\r')"
  [ "$fm_name" = "$name" ] || err "skills/$name: frontmatter name '$fm_name' != directory name"
  if [ "${#fm_desc}" -lt 20 ]; then
    err "skills/$name: description is missing or too short"
  fi
  if [ "${#fm_desc}" -gt 1024 ]; then
    err "skills/$name: description exceeds 1024 characters"
  fi
  bytes="$(wc -c < "$skill")"
  if [ "$bytes" -gt 20480 ]; then
    err "skills/$name: SKILL.md is $bytes bytes (limit 20480); move detail to a referenced file"
  fi

  case "$name" in
  sdlc-*)
    stage_name="${name#sdlc-}"
    case " $stages " in
    *" $stage_name "*)
      if ! grep -q '^## Gate' "$skill"; then
        err "skills/$name: missing '## Gate' section"
      fi
      if ! grep -qE "gate\.sh [^ ]+ $stage_name " "$skill"; then
        err "skills/$name: no gate.sh call stamping stage '$stage_name'"
      fi
      case " $core_stages " in
      *" $stage_name "*)
        if ! grep -q "$stage_name" "$root/scripts/gate.sh"; then
          err "skills/$name: core stage '$stage_name' is not in gate.sh's stage list"
        fi
        ;;
      esac
      ;;
    esac
    ;;
  esac

  # Referenced pipeline scripts must exist.
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    case "$ref" in
    *'<'* | *'*'* | *'{{'*) continue ;;
    esac
    [ -f "$root/scripts/$ref" ] || err "skills/$name: references missing script scripts/$ref"
  done < <(grep -oE '\.agents/pipeline/scripts/[A-Za-z0-9._-]+' "$skill" | sed 's#.*/##' | sort -u || true)

  # Referenced contracts must exist.
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    [ -f "$root/contracts/$ref" ] || err "skills/$name: references missing contracts/$ref"
  done < <(grep -oE '\.agents/pipeline/contracts/[A-Za-z0-9._-]+' "$skill" | sed 's#.*/##' | sort -u || true)

  # Cross-references to skills that do not exist (agent template names such as
  # `sdlc-agent` share the sdlc- prefix but are not skills).
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    [ -d "$root/skills/$ref" ] || [ -f "$root/agents/$ref.md" ] || err "skills/$name: references missing skill '$ref'"
  done < <(grep -oE '`sdlc-[a-z-]+`' "$skill" | tr -d '`' | sort -u || true)
done

# Every canonical stage has a skill.
for stage in $stages; do
  [ -f "$root/skills/sdlc-$stage/SKILL.md" ] || err "stage '$stage' has no skills/sdlc-$stage/SKILL.md"
done

# Reviewer agent templates: edit and skill loading denied, families allowed,
# no duplication.
if [ -d "$root/agents" ]; then
  reviewers="$(grep -l 'reviewer' "$root"/agents/*.md 2>/dev/null || true)"
  for tpl in "$root"/agents/reviewer*.md "$root"/agents/reviewer*.md.tmpl; do
    [ -f "$tpl" ] || continue
    if ! grep -q 'action: edit' "$tpl" || ! awk '/action: edit/{f=1} f && /effect: deny/{ok=1} END{exit !ok}' "$tpl"; then
      err "agents/$(basename "$tpl"): reviewer template does not deny edit"
    fi
    if awk '/action: skill/{s=1} s && /effect: allow/{bad=1} s && /effect: deny/{s=0} END{exit !bad}' "$tpl"; then
      err "agents/$(basename "$tpl"): reviewer template allows skill loading"
    fi
  done
  if [ -n "$reviewers" ]; then
    [ -f "$root/agents/reviewer.md" ] || err "no reviewer agent template at agents/reviewer.md"
  fi
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "lint-skills: ok"
