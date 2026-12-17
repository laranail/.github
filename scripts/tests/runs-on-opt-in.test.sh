#!/usr/bin/env bash
# Guards the RUNS_ON self-hosted opt-in in the shared workflows:
#
#   bash scripts/tests/runs-on-opt-in.test.sh
#
# It reads the real workflow files rather than a fixture, because they are the
# subject. Three things have to hold, and each has already been a way to get this
# wrong:
#
#   1. A job that may run on a self-hosted runner carries the whole opt-in: the
#      fromJSON(vars.RUNS_ON) selector AND the fork guard. The selector without the
#      guard would run a stranger's pull request on the owner's machine.
#   2. A workflow whose jobs handle a secret carries none of it. ci.md: nothing
#      secret on a self-hosted runner.
#   3. The job names do not move. Job names are the required status-check contexts
#      on the default branch; renaming one makes its check never report, and every
#      merge in every calling repository blocks for good.
#
# "No findings" is this guard's normal answer, which is also what a broken search
# returns, so it drives a positive and a negative control and asserts how many
# files it read before it reports anything.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
wf=$(cd "$here/../../.github/workflows" && pwd)

fail=0
bad() { printf 'FAIL: %s\n' "$1"; fail=1; }
ok() { printf 'ok   %s\n' "$1"; }

selector='fromJSON(vars.RUNS_ON)'
forkguard='head.repo.full_name == github.repository'

# May send jobs to a self-hosted runner.
optin=(tests.yml static-analysis.yml)
# Must not: every job in these handles a secret.
hosted=(security.yml release.yml)

# --- how much was inspected, so a glob that stopped matching cannot read clean ---
files=$(find "$wf" -name '*.yml' | wc -l | tr -d ' ')
if [ "$files" -ge 6 ]; then ok "inspected $files workflow files"
else bad "only $files workflow files under $wf; expected at least 6"; fi

# --- controls, in the same invocation, before any real subject is read ---
if grep -qF 'runs-on' "$wf/tests.yml"; then ok "positive control: the matcher finds runs-on"
else bad "positive control: no runs-on found in tests.yml, so the matcher is broken"; fi

if grep -qF 'zzqq-not-a-thing' "$wf/tests.yml"; then
  bad "negative control: matched a string that cannot be present"
else ok "negative control: a string that cannot match does not"; fi

# --- 1. every opted-in job carries the whole opt-in, in the SAME expression ---
# Counting selectors and guards separately would pass a file where one job has two
# guards and another has none, so each runs-on block is read on its own.
for f in "${optin[@]}"; do
  report=$(awk -v sel="$selector" -v grd="$forkguard" '
    /^[[:space:]]+runs-on:/ { inblock = 1; block = $0; next }
    inblock && /^[[:space:]]*[a-zA-Z_-]+:/ && !/^[[:space:]]+(\$\{\{|&&|\|\|)/ {
      inblock = 0
      if (index(block, sel)) { n++; if (!index(block, grd)) missing++ }
      block = ""
    }
    inblock { block = block " " $0 }
    END {
      if (inblock && index(block, sel)) { n++; if (!index(block, grd)) missing++ }
      printf "%d %d", n+0, missing+0
    }' "$wf/$f")
  n=${report% *}; missing=${report#* }
  if [ "$n" -eq 0 ]; then
    bad "$f carries no $selector, so the opt-in is absent"
  elif [ "$missing" -ne 0 ]; then
    bad "$f: $missing of $n opted-in job(s) have no fork guard in the same runs-on expression"
  else
    ok "$f: $n job(s) opted in, each with the fork guard in its own expression"
  fi
done

# --- 2. secret-handling workflows stay on hosted runners ---
for f in "${hosted[@]}"; do
  if grep -qF 'vars.RUNS_ON' "$wf/$f"; then
    bad "$f handles secrets and must not reference vars.RUNS_ON"
  else ok "$f: no opt-in, as it handles secrets"; fi
done

# --- 3. the required status-check contexts have not been renamed ---
names=(
  'name: Pint (formatting)'
  'name: PHPStan'
  'name: Rector (dry-run)'
  'name: Bash-elimination gate (ADR-007)'
)
# Exact comparison of the trimmed line. A substring test passes a rename to a
# LONGER name -- "name: PHPStan" still occurs inside "name: PHPStan analysis" --
# which is the one rename most likely to happen.
for n in "${names[@]}"; do
  if awk -v want="$n" '{ line = $0; sub(/^[[:space:]]+/, "", line); if (line == want) found = 1 }
                       END { exit !found }' "$wf/static-analysis.yml"; then
    ok "context intact: ${n#name: }"
  else
    bad "a required check context was renamed or removed: ${n#name: }"
  fi
done

# The pest job name carries matrix expressions, so its opening is anchored at the
# start of the trimmed line rather than compared whole.
if awk '{ line = $0; sub(/^[[:space:]]+/, "", line)
          if (index(line, "name: PHP ${{ matrix.php }}") == 1) found = 1 }
        END { exit !found }' "$wf/tests.yml"; then
  ok "context intact: the pest matrix job name"
else
  bad "the pest job name changed; its four required contexts would stop reporting"
fi

[ "$fail" -eq 0 ] || { printf '\n%s\n' "runs-on opt-in guard: FAILED"; exit 1; }
printf '\n%s\n' "runs-on opt-in guard: all checks passed"
