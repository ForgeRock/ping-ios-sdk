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
# Requires Python 3.10+, diff-cover[toml] 10.6.0 and, unless --coverage-file is
# used, xcresultparser 1.9.3. CI installs pinned diff-cover from a trusted copy
# of .github/diff-cover/requirements.txt. The test producer installs
# xcresultparser in build-and-test.yaml.

set -euo pipefail

CONFIG="${DIFF_COVERAGE_CONFIG:-pyproject.toml}"
REQUIREMENTS="${DIFF_COVERAGE_REQUIREMENTS:-.github/diff-cover/requirements.txt}"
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

analysis_failed() {
  # Do not let the summary renderer mistake a partial report for a real result.
  rm -f -- "$REPORT_DIR/diff-coverage.md" \
    "$REPORT_DIR/diff-coverage.html" "$REPORT_DIR/diff-coverage.json" \
    "$REPORT_DIR/analysis.status"
  die "$@"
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
# Never let an early exit or a failed diff-cover invocation reuse an old report.
rm -f -- "$REPORT_DIR/diff-coverage.md" \
  "$REPORT_DIR/diff-coverage.html" "$REPORT_DIR/diff-coverage.json" \
  "$REPORT_DIR/analysis.status"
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
  pipx install 'diff-cover[toml]==10.6.0'
  or: python3 -m pip install --user 'diff-cover[toml]==10.6.0'   (Python 3.10+)"
[ -f "$REQUIREMENTS" ] || die "requirements file '$REQUIREMENTS' not found"
PINNED="$(sed -n 's/^diff-cover\(\[[^]]*\]\)\?==//p' "$REQUIREMENTS" | head -1)"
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

# CI exports which optional modules were present in the tested workspace. Missing
# line entries otherwise look like zero measured lines and can falsely pass.
METADATA_FILE="${COVERAGE_METADATA_FILE:-$(dirname "$COVERAGE_FILE")/coverage-metadata.json}"
if [ -f "$METADATA_FILE" ] && grep -q '^+++ b/Recognize/Recognize/.*\.swift$' "$DIFF_FILE"; then
  RECOGNIZE_MEASURED="$(python3 - "$METADATA_FILE" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as metadata_file:
    metadata = json.load(metadata_file)
measured = metadata.get("recognize_measured")
if not isinstance(measured, bool):
    raise ValueError("recognize_measured must be a boolean")
print("true" if measured else "false")
PY
)" || die "invalid coverage metadata '$METADATA_FILE'"
  if [ "$RECOGNIZE_MEASURED" != "true" ]; then
    echo "diff-coverage: Recognize changed but was not built; its coverage is unavailable" >&2
    write_report_note "Coverage unavailable: Recognize changed but was not included in the test build."
    exit 2
  fi
fi

# Fail closed when exported production paths cannot be resolved in this checkout.
# External paths and files without executable entries are exempt, but one valid file
# must not hide another production file whose coverage is misaligned.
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
covered_entries = [
    element
    for element in root.iter()
    if element.tag.rsplit("}", 1)[-1] == "class" and "filename" in element.attrib
]
if not covered_entries:
    raise SystemExit("The Cobertura report contains no source files")

resolved_production_paths = set()
unresolved_production_paths = set()
for element in covered_entries:
    name = element.attrib["filename"].removeprefix("./")
    candidate = Path(name)
    if not candidate.is_absolute():
        candidate = repository / candidate
    try:
        relative = candidate.resolve().relative_to(repository)
    except ValueError:
        continue

    # Match the production-only pathspec used to construct changes.diff.
    parts = relative.parts
    is_production = (
        relative.suffix == ".swift"
        and parts[0] not in {"SampleApps", "PingTestHost"}
        and not any(part.endswith("Tests") for part in parts[:-1])
    )
    if not is_production:
        continue
    if candidate.is_file():
        resolved_production_paths.add(name)
        continue

    has_executable_entries = any(
        child.tag.rsplit("}", 1)[-1] == "line"
        and "number" in child.attrib
        and "hits" in child.attrib
        for child in element.iter()
    )
    if has_executable_entries:
        unresolved_production_paths.add(name)

if unresolved_production_paths:
    print("Unresolved production coverage paths:", file=sys.stderr)
    print("\n".join(sorted(unresolved_production_paths)), file=sys.stderr)
    raise SystemExit(1)
if not resolved_production_paths:
    print("No production coverage path resolves to a file in", repository, file=sys.stderr)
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
[ "$RC" -le 1 ] || analysis_failed "diff-cover analysis failed with exit code $RC"

# diff-cover also uses exit 1 for some analysis failures. Only classify it as a
# below-threshold result when this run produced every complete output artifact.
for report in diff-coverage.md diff-coverage.html diff-coverage.json; do
  [ -s "$REPORT_DIR/$report" ] \
    || analysis_failed "diff-cover failed or did not produce $report; coverage was not evaluated"
done
python3 - "$REPORT_DIR/diff-coverage.json" <<'PY' \
  || analysis_failed "diff-cover produced an incomplete JSON report; coverage was not evaluated"
import json
import sys

with open(sys.argv[1], encoding="utf-8") as report_file:
    report = json.load(report_file)
required = {"total_num_lines", "total_num_violations", "total_percent_covered", "src_stats"}
if not required.issubset(report) or not isinstance(report["src_stats"], dict):
    raise ValueError("Missing required diff-coverage fields")
PY

# CI may forgive a below-threshold result in advisory mode, but only after all
# reports above have been validated. Any earlier exit 1 remains a setup failure.
if [ "$RC" -eq 1 ]; then
  printf '%s\n' 'below-threshold' > "$REPORT_DIR/analysis.status" \
    || analysis_failed "could not record the validated diff-coverage result"
fi
exit "$RC"
