#!/usr/bin/env bash
#
# Copyright (c) 2026 Ping Identity Corporation. All rights reserved.
#
# This software may be modified and distributed under the terms
# of the MIT license. See the LICENSE file for details.
#

# Coverage of the production Swift lines YOU changed, using Xcode coverage and diff-cover.
# SDKS-5548 / PLAT-68. Settings live in pyproject.toml.
#
# Usage:
#   ./diff-coverage.sh                    run PingTestHost with coverage, then check changes
#   ./diff-coverage.sh --no-tests         reuse TestResults.xcresult from the last test run
#   ./diff-coverage.sh --coverage-file X  use an existing repository-relative Cobertura XML
#   ./diff-coverage.sh --base <ref>       compare against <ref> instead of compare_branch
#   ./diff-coverage.sh --committed-only   ignore staged, unstaged and untracked changes
#   ./diff-coverage.sh --report-dir D     write reports into D (default: build/diff-coverage)
#   ./diff-coverage.sh --ci               --no-tests --committed-only; BASE_SHA / BASE_REPO
#                                         select the base; normally used with --coverage-file
#
# Exit codes: 0 = at/above the threshold or nothing to measure; 1 = below the threshold;
# 2 = the check could not run (missing tools, bad base, conversion/path mismatch, ...).
# Requires Python 3.10+, diff-cover 10.6.0 and, unless --coverage-file is used,
# xcresultparser 1.9.3. CI installs the pinned diff-cover from
# .github/diff-cover/requirements.txt and xcresultparser in build-and-test.yaml.

set -euo pipefail

CONFIG="pyproject.toml"
REQUIREMENTS=".github/diff-cover/requirements.txt"
RESULT_BUNDLE="TestResults.xcresult"
WORKSPACE="${WORKSPACE:-SampleApps/Ping.xcworkspace}"
SCHEME="${SCHEME:-PingTestHost}"
DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 17,OS=26.2}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-DerivedData}"
ZERO_SHA="0000000000000000000000000000000000000000"

BASE="${BASE_SHA:-}"
BASE_REPO="${BASE_REPO:-}"
RUN_TESTS=1
COMMITTED_ONLY=0
COVERAGE_FILE=""
REPORT_DIR="build/diff-coverage"

usage() {
  sed -n '/^# Coverage of the production/,/^# xcresultparser in build-and-test.yaml/p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
  echo "diff-coverage: $*" >&2
  exit 2
}

write_report_note() {
  mkdir -p "$REPORT_DIR"
  printf '%s\n' "$1" > "$REPORT_DIR/diff-coverage.md"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --no-tests) RUN_TESTS=0 ;;
    --coverage-file)
      shift
      [ $# -gt 0 ] || die "--coverage-file needs a value"
      COVERAGE_FILE="$1"
      RUN_TESTS=0
      ;;
    --committed-only) COMMITTED_ONLY=1 ;;
    --ci) RUN_TESTS=0; COMMITTED_ONLY=1 ;;
    --base)
      shift
      [ $# -gt 0 ] || die "--base needs a value"
      BASE="$1"
      ;;
    --report-dir)
      shift
      [ $# -gt 0 ] || die "--report-dir needs a value"
      REPORT_DIR="$1"
      ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option '$1' (try --help)" ;;
  esac
  shift
done

cd "$(git rev-parse --show-toplevel)"
[ -f "$CONFIG" ] || die "$CONFIG not found in $(pwd); merge the base branch into this branch"

# --- Resolve the comparison base and build one diff aligned with the measured code. ----------
[ "$BASE" != "$ZERO_SHA" ] || BASE=""
if [ -z "$BASE" ]; then
  BASE="$(sed -n 's/^compare_branch *= *"\(.*\)".*/\1/p' "$CONFIG" | head -1)"
  [ -n "$BASE" ] || die "no base: pass --base <ref> or set compare_branch in $CONFIG"
  if [ "$COMMITTED_ONLY" -eq 0 ] && [[ "$BASE" == origin/* ]]; then
    git fetch --no-tags --quiet origin "${BASE#origin/}" \
      || echo "diff-coverage: warning: could not fetch $BASE; using the local copy" >&2
  fi
fi
if ! git cat-file -e "$BASE^{commit}" 2>/dev/null; then
  if [ -n "$BASE_REPO" ]; then
    git fetch --no-tags --quiet "https://github.com/${BASE_REPO}.git" "$BASE" || true
  elif [[ "$BASE" == origin/* ]]; then
    git fetch --no-tags --quiet origin "${BASE#origin/}" || true
  fi
  git cat-file -e "$BASE^{commit}" 2>/dev/null \
    || die "base '$BASE' not found (try: git fetch origin)"
fi
MERGE_BASE="$(git merge-base "$BASE" HEAD 2>/dev/null)" \
  || die "no merge base between '$BASE' and HEAD; use a full-history checkout"

mkdir -p "$REPORT_DIR"
DIFF_FILE="$REPORT_DIR/changes.diff"
: > "$DIFF_FILE"

# Test code must not dilute production coverage. The same pathspec selects tracked,
# staged, unstaged and untracked changes, so diff-cover needs no second set of filters.
PATHSPEC=(
  '*.swift'
  ':(exclude,glob)SampleApps/**'
  ':(exclude,glob)PingTestHost/**'
  ':(exclude,glob)**/*Tests/**'
)
if [ "$COMMITTED_ONLY" -eq 0 ]; then
  git diff --no-ext-diff --find-renames "$MERGE_BASE" \
    -- "${PATHSPEC[@]}" > "$DIFF_FILE"
else
  git diff --no-ext-diff --find-renames "$MERGE_BASE" HEAD \
    -- "${PATHSPEC[@]}" > "$DIFF_FILE"
fi

# `git diff <merge-base>` already combines committed, staged and unstaged tracked edits.
# Add untracked Swift files explicitly; diff-cover's separate include-untracked mode would
# reintroduce line-coordinate mismatches between multiple diffs.
if [ "$COMMITTED_ONLY" -eq 0 ]; then
  while IFS= read -r -d '' file; do
    rc=0
    git diff --no-index -- /dev/null "$file" >> "$DIFF_FILE" || rc=$?
    [ "$rc" -le 1 ] || die "could not add untracked file '$file' to the diff"
  done < <(git ls-files --others --exclude-standard -z -- "${PATHSPEC[@]}")
fi

if [ ! -s "$DIFF_FILE" ] || ! grep -qE '^\+($|[^+])' "$DIFF_FILE"; then
  echo "Diff coverage: no added production Swift lines against $BASE. Nothing to check."
  write_report_note "No added production Swift lines against $BASE. Nothing to check."
  exit 0
fi

# --- Validate the pinned analysis tool. -------------------------------------------------------
command -v python3 >/dev/null 2>&1 || die "python3 is required (Python 3.10+)"
command -v diff-cover >/dev/null 2>&1 || die "diff-cover is not installed. Install it with:
  pipx install diff-cover==10.6.0
  or: python3 -m pip install --user diff-cover==10.6.0   (Python 3.10+)"
PINNED="$(sed -n 's/^diff-cover==//p' "$REQUIREMENTS" | head -1)"
INSTALLED="$(diff-cover --version 2>/dev/null | awk '{print $2}')"
if [ -n "$PINNED" ] && [ "$INSTALLED" != "$PINNED" ]; then
  die "diff-cover $INSTALLED is installed, but $PINNED is required; see $REQUIREMENTS"
fi

# --- Run the established test host and/or export Cobertura. ----------------------------------
if [ "$RUN_TESTS" -eq 1 ]; then
  command -v xcodebuild >/dev/null 2>&1 || die "xcodebuild is required to run tests"
  # Xcode refuses to overwrite an existing result bundle. This is the fixed, gitignored
  # bundle generated by this script and by build-and-test.yaml, not a user-selected path.
  rm -rf -- "$RESULT_BUNDLE"
  COMMON_ARGS=(
    -workspace "$WORKSPACE"
    -scheme "$SCHEME"
    -destination "$DESTINATION"
    -derivedDataPath "$DERIVED_DATA_PATH"
    -enableCodeCoverage YES
  )
  echo "Diff coverage: building $SCHEME with coverage enabled"
  xcodebuild build-for-testing "${COMMON_ARGS[@]}" \
    -clonedSourcePackagesDirPath SourcePackages \
    COMPILER_INDEX_STORE_ENABLE=NO \
    || { rc=$?; echo "diff-coverage: build-for-testing failed; coverage was not evaluated" >&2; exit "$rc"; }
  echo "Diff coverage: running $SCHEME"
  xcodebuild test-without-building "${COMMON_ARGS[@]}" \
    -resultBundlePath "$RESULT_BUNDLE" \
    -parallel-testing-enabled NO \
    -parallel-testing-worker-count 1 \
    -retry-tests-on-failure \
    || { rc=$?; echo "diff-coverage: tests failed; coverage was not evaluated" >&2; exit "$rc"; }
fi

if [ -z "$COVERAGE_FILE" ]; then
  [ -d "$RESULT_BUNDLE" ] || die "$RESULT_BUNDLE not found; run tests first"
  command -v xcresultparser >/dev/null 2>&1 \
    || die "xcresultparser 1.9.3 is required; see .github/workflows/build-and-test.yaml"
  COVERAGE_FILE="$REPORT_DIR/cobertura.xml"
  rc=0
  xcresultparser -o cobertura --project-root "$(pwd)/" "$RESULT_BUNDLE" \
    > "$COVERAGE_FILE" || rc=$?
  [ "$rc" -eq 0 ] || die "xcresultparser failed with exit code $rc"
fi
[ -s "$COVERAGE_FILE" ] || die "Cobertura report '$COVERAGE_FILE' is missing or empty"

# Fail closed when exported paths cannot be resolved in this checkout. This catches
# absolute-path/export mismatches without failing protocol- or comment-only files that
# legitimately have no executable coverage entries of their own.
python3 - "$COVERAGE_FILE" "$(pwd)" <<'PY' \
  || die "Cobertura paths do not resolve in this checkout; regenerate with --project-root"
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

coverage_file, repository_arg = sys.argv[1:]
repository = Path(repository_arg).resolve()
root = ET.parse(coverage_file).getroot()
if root.tag.rsplit("}", 1)[-1] != "coverage":
    raise SystemExit("Not a Cobertura coverage document")
covered_paths = {
    element.attrib["filename"].removeprefix("./")
    for element in root.iter()
    if element.tag.rsplit("}", 1)[-1] == "class" and "filename" in element.attrib
}
if not covered_paths:
    raise SystemExit("The Cobertura report contains no source files")
for name in covered_paths:
    candidate = Path(name)
    if not candidate.is_absolute():
        candidate = repository / candidate
    try:
        candidate.resolve().relative_to(repository)
    except ValueError:
        continue
    if candidate.is_file():
        break
else:
    print("No coverage path resolves to a file in", repository, file=sys.stderr)
    print("Example coverage paths:", ", ".join(sorted(covered_paths)[:5]), file=sys.stderr)
    raise SystemExit(1)
PY

# --- Evaluate the single unified diff against line coverage. ---------------------------------
ARGS=(
  -c "$CONFIG"
  --diff-file "$DIFF_FILE"
  --format "markdown:$REPORT_DIR/diff-coverage.md,html:$REPORT_DIR/diff-coverage.html,json:$REPORT_DIR/diff-coverage.json"
)
RC=0
diff-cover "$COVERAGE_FILE" "${ARGS[@]}" || RC=$?
exit "$RC"
