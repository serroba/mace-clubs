#!/usr/bin/env bash
# Exercise the real pinned Rafiki CLI through the coverage Makefile targets
# without requiring the Garmin SDK or simulator. Keep all fixtures temporary.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
rafiki=$(command -v "${RAFIKI:-rafiki}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work"/{tools,source,guided/public/source,tmp}
cp "$repo"/{Makefile,monkey.jungle,manifest.xml,.gitignore} "$work/"
cp "$repo/tools/rafiki-coverage.sh" "$work/tools/"
cd "$work"

# Use a function in each scope rather than relying on today's generated
# guided catalogue (which happens to have no reportable function bodies).
printf 'function mainProbe() { return 1; }\n' > source/App.mc
printf 'function guidedProbe() { return 2; }\n' > guided/public/source/Generated.mc
git init -q

# Intercept only simulator execution, still passing the real coverage test
# command to Rafiki in --dry-run mode so its manifest comes from the CLI.
export REAL_RAFIKI="$rafiki"
cat > rafiki-dry-run <<'WRAPPER'
#!/usr/bin/env bash
exec "$REAL_RAFIKI" "$@" --dry-run
WRAPPER
chmod +x rafiki-dry-run
touch developer_key.der

for device in instinct3solar45mm instinct2; do
  rm -f tmp/stale-coverage.mc
  make coverage-instrument DEVICE="$device" RAFIKI="$rafiki" JAVA=java
  cp bin/coverage/coverage-manifest.tsv clean.tsv
  grep -q mainProbe clean.tsv
  if [[ "$device" == instinct2 ]]; then
    if grep -q guidedProbe clean.tsv; then
      echo "reduced coverage includes a guided-only function" >&2
      exit 1
    fi
    test "$(wc -l < clean.tsv | tr -d ' ')" = 1
  else
    grep -q guidedProbe clean.tsv
    test "$(wc -l < clean.tsv | tr -d ' ')" = 2
  fi

  printf 'function staleCoverageSentinel() { return 42; }\n' > tmp/stale-coverage.mc
  git check-ignore -q tmp/stale-coverage.mc
  make coverage-instrument DEVICE="$device" RAFIKI="$rafiki" JAVA=java
  cmp clean.tsv bin/coverage/coverage-manifest.tsv

  # The local unit path has to use precisely the same manifest and IDs as
  # the instrumentation path used by coverage-e2e and coverage-all.
  make coverage DEVICE="$device" RAFIKI="$work/rafiki-dry-run" JAVA=java
  cmp clean.tsv bin/coverage/coverage-manifest.tsv

  for target in coverage-e2e coverage-all; do
    # These need a real simulator to execute; dry-run their shared
    # prerequisite and guard against accidentally instrumenting twice.
    plan=$(make -n "$target" DEVICE="$device" RAFIKI="$rafiki" JAVA=java \
      MONKEYC=monkeyc MONKEYDO=monkeydo CONNECTIQ=connectiq)
    test "$(printf '%s\n' "$plan" | grep -c 'rafiki-coverage.sh .* instrument')" = 1
  done
done

# A broken/missing base sourcePath must fail closed, not silently revert to
# the whole-project walk. Do this last; the fixture's jungle is disposable.
sed '/^base\.sourcePath/d' monkey.jungle > stripped.jungle
mv stripped.jungle monkey.jungle
if make coverage-instrument DEVICE=instinct3solar45mm RAFIKI="$rafiki" JAVA=java; then
  echo "missing sourcePath unexpectedly passed" >&2
  exit 1
fi
echo "coverage source scopes and manifest IDs verified (standard + reduced)"
