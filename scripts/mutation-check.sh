#!/usr/bin/env bash
# Non-vacuousness check for the regression gate's guards (#134).
#
# Deletes each guard in scripts/lib/baseline-compare.py (and one in
# scripts/regression-gate.sh) independently, re-runs RegressionBaselineTests,
# and prints how many assertions each deletion breaks. A guard that scores 0 is
# indistinguishable from its absence — the compare script's own words for that
# are "not a guard, it is a comment with syntax", and #134 exists because the
# gate's reassuring output had outrun what it could actually prove.
#
# The counts in CHANGELOG.md and in PR #140 come from this script. It is
# committed so a reader holding only the diff can re-run the claim rather than
# trust it, which is the same standard the change asks of the gate's own log.
#
#   ./scripts/mutation-check.sh
#
# Everything runs in a temporary git worktree of HEAD, so the checkout you are
# working in is never touched. That worktree builds from scratch, which takes a
# few minutes. Uncommitted changes are therefore NOT measured; commit first.
set -euo pipefail

cd "$(dirname "$0")/.."

COMPARE=scripts/lib/baseline-compare.py
GATE=scripts/regression-gate.sh
if [ -n "$(git status --porcelain "$COMPARE" "$GATE" Tests/BestASRKitTests/RegressionBaselineTests.swift)" ]; then
  echo "! warning: uncommitted changes to the gate or its tests are not measured — this runs on HEAD" >&2
fi

ROOT=$(pwd)
HOLD=$(mktemp -d)
TREE="$HOLD/tree"
trap 'cd "$ROOT"; git worktree remove --force "$TREE" >/dev/null 2>&1 || true; rm -rf "$HOLD"' EXIT
git worktree add --quiet --detach "$TREE" HEAD
cd "$TREE"

# Build once so each case is a test run, not a rebuild.
swift build --build-tests >"$HOLD/build.log" 2>&1 || {
  echo "✗ the test build failed:" >&2; tail -20 "$HOLD/build.log" >&2; exit 1; }

# Prints the number of failed assertions and returns the test command's status.
count() {
  local rc=0
  swift test --skip-build --filter RegressionBaselineTests >"$HOLD/run.log" 2>&1 || rc=$?
  grep -c 'recorded an issue' "$HOLD/run.log" || true
  return "$rc"
}

restore() { git checkout --quiet -- "$COMPARE" "$GATE"; }

printf '%-34s %s\n' "guard deleted" "assertions broken"
printf '%-34s %s\n' "----------------------------------" "-----------------"
# The control must pass. Otherwise its own failures would be counted as evidence
# for every guard below.
if ! control=$(count) || [ "$control" != 0 ]; then
  echo "✗ the unmodified tree does not pass ($control assertion(s) failed) — nothing below would mean anything" >&2
  tail -20 "$HOLD/run.log" >&2
  exit 1
fi
printf '%-34s %s\n' "(none — control)" "$control"

# file:sed-expression:label
CASES=(
  "$COMPARE:s/^EFFECTIVE_THRESHOLD_MAX = 0.5/EFFECTIVE_THRESHOLD_MAX = float(\"inf\")/:effective-threshold (golden + sum)"
  "$COMPARE:s/^    expected = data.get(\"expected_corpora\")/    expected = None/:completeness anchor"
  "$COMPARE:s/if not math.isfinite(number):/if False:/:isfinite"
  "$COMPARE:s/    if isinstance(value, bool):/    if False:/:boolean guard"
  "$COMPARE:s/^TOLERANCE_MAX = 0.25/TOLERANCE_MAX = float(\"inf\")/:TOLERANCE_MAX"
  "$COMPARE:s/except (TypeError, ValueError, OverflowError):/except (TypeError, ValueError):/:OverflowError"
  "$COMPARE:s/^ERROR_RATE_MAX = 100.0/ERROR_RATE_MAX = float(\"inf\")/:ERROR_RATE_MAX"
  "$COMPARE:s/^_MAX_ECHO = 120/_MAX_ECHO = 10**9/:echo cap"
  "$GATE:s/^    expected = json.load(open(anchor_path))/    expected = None/:gate anchor wiring"
)

FAILED=0
for case in "${CASES[@]}"; do
  file="${case%%:*}"; rest="${case#*:}"
  expr="${rest%:*}"; label="${rest##*:}"
  sed -i '' "$expr" "$file"
  if ! git diff --quiet "$file"; then
    n=$(count) || true
  else
    n="PATTERN NOT FOUND"   # the guard moved; the mutation silently applied to nothing
    FAILED=1
  fi
  printf '%-34s %s\n' "$label" "$n"
  [ "$n" = "0" ] && FAILED=1
  restore
done

echo
if [ "$FAILED" = "1" ]; then
  echo "✗ a guard scored 0, or a mutation pattern no longer matches." >&2
  echo "  Either the guard is inert and should be deleted rather than kept," >&2
  echo "  or it needs a test that can tell it from its absence." >&2
  exit 1
fi
echo "✓ every guard listed above is load-bearing."
