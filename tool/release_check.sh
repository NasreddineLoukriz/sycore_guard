#!/usr/bin/env bash
# Deterministic release gate for sycore_guard.
#
# Usage: ./tool/release_check.sh X.Y.Z
#
# It fails (exit 1) unless:
#   - pubspec.yaml version matches X.Y.Z
#   - CHANGELOG.md has a "## [X.Y.Z]" section
#   - the roadmap mentions vX.Y.Z
#   - tag vX.Y.Z does not already exist
#   - there are no whitespace errors
#   - flutter analyze is clean
#   - flutter test passes
#
# See docs/08-بروتوكول-الإصدارات.md.

set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 X.Y.Z" >&2
  exit 2
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

roadmap="docs/07-خطة-الإصلاحات-والإصدارات.md"
analyze_log="${TMPDIR:-/tmp}/sycore_analyze.log"
test_log="${TMPDIR:-/tmp}/sycore_test.log"
fail=0

ok()    { printf 'OK   %s\n' "$*"; }
bad()   { printf 'FAIL %s\n' "$*"; fail=1; }

# 1. pubspec version (single source of truth)
if grep -Eq "^version: ${version}$" pubspec.yaml; then
  ok "pubspec version = ${version}"
else
  bad "pubspec version is not ${version}"
fi

# 2. CHANGELOG section
if grep -Fq "## [${version}]" CHANGELOG.md; then
  ok "CHANGELOG has [${version}]"
else
  bad "CHANGELOG has no [${version}] section"
fi

# 3. roadmap mentions the tag
if grep -Fq "v${version}" "$roadmap"; then
  ok "roadmap mentions v${version}"
else
  bad "roadmap does not mention v${version}"
fi

# 4. tag is free
if git rev-parse -q --verify "refs/tags/v${version}" >/dev/null; then
  bad "tag v${version} already exists"
else
  ok "tag v${version} is free"
fi

# 5. whitespace (staged and unstaged)
if git diff --check >/dev/null 2>&1 && git diff --cached --check >/dev/null 2>&1; then
  ok "no whitespace errors"
else
  bad "whitespace errors"
fi

# 6. analyze
if flutter analyze >"$analyze_log" 2>&1; then
  ok "flutter analyze"
else
  bad "flutter analyze (see ${analyze_log})"
fi

# 7. tests
if flutter test >"$test_log" 2>&1; then
  ok "flutter test"
else
  bad "flutter test (see ${test_log})"
fi

if [[ "$fail" -ne 0 ]]; then
  printf '\nRELEASE GATE FAILED for v%s\n' "$version"
  exit 1
fi

printf '\nRELEASE GATE PASSED for v%s\n' "$version"
