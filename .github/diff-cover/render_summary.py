#!/usr/bin/env python3
#
# Copyright (c) 2026 Ping Identity Corporation. All rights reserved.
#
# This software may be modified and distributed under the terms
# of the MIT license. See the LICENSE file for details.
#

"""Render the diff-cover result as a compact GitHub job-summary card.

Usage: REPORT_DIR=<dir> RC=<exit-code> [BASE_SHA=<sha>] python3 render_summary.py

Reads diff-coverage.json (and diff-coverage.md for a no-changes note) from
REPORT_DIR. Markdown goes to stdout. Invalid or incomplete reports fail loudly.
"""

import json
import os
import sys
from pathlib import Path


def percent(value):
    """Render diff-cover's raw float with at most one decimal place."""
    return f"{float(value):.1f}".rstrip("0").rstrip(".")


report_dir = Path(os.environ["REPORT_DIR"])
rc = int(os.environ["RC"])
base_sha = os.environ.get("BASE_SHA", "")
report = report_dir / "diff-coverage.json"
note = report_dir / "diff-coverage.md"

print("## Diff coverage (changed production Swift lines)\n")
if report.is_file():
    data = json.loads(report.read_text(encoding="utf-8"))
    total = data["total_num_lines"]
    missing = data["total_num_violations"]
    coverage = percent(data["total_percent_covered"])
    icon = "✅" if rc == 0 else "⚠️"
    print(
        f"**{icon} {coverage}%** of **{total}** changed lines covered "
        f"· **{total - missing}** covered, **{missing}** missing\n"
    )

    print("| File | Lines covered | Missing lines | Coverage |")
    print("|---|---:|---|---:|")
    for path, stats in sorted(data["src_stats"].items()):
        measured = len(stats["covered_lines"]) + len(stats["violation_lines"])
        if measured == 0:
            continue
        covered = measured - len(stats["violation_lines"])
        lines = ", ".join(str(n) for n in stats["violation_lines"])
        print(
            f"| `{path}` | {covered}/{measured} | {lines or '—'} "
            f"| {percent(stats['percent_covered'])}% |"
        )
    print()
    base = f"`{base_sha[:12]}…HEAD`" if base_sha else "the PR base branch"
    print(
        f"<sub>Compared against {base}. Lines exercised only by BrowserStack "
        "tests are not counted.</sub>"
    )
elif note.is_file():
    print(f"ℹ️ {note.read_text(encoding='utf-8').strip()}")
else:
    print(
        "❌ The diff-coverage report could not be generated. "
        "See this step's log for details.\n"
    )
    print("<details><summary>Error log</summary>\n\n```text")
    log = report_dir / "run.log"
    if log.is_file():
        print("\n".join(log.read_text(encoding="utf-8").splitlines()[-40:]))
    print("```\n</details>")

print("\n<details><summary>What does this measure?</summary>\n")
print(
    "Coverage of the **production Swift lines changed by this PR only**, using "
    "the `PingTestHost` result and "
    "[`diff-cover`](https://github.com/Bachmann1234/diff_cover) — not whole-tree "
    "coverage. Sample app, test-host, and test-source changes are excluded."
)
print(
    "\nRun the same check locally with `./diff-coverage.sh`. The threshold lives "
    "in `pyproject.toml` and this job is the authoritative check.\n"
)
print(
    "The full HTML and Markdown reports are attached to the **Diff coverage** "
    "job as the `diff-coverage-report` artifact."
)
print("</details>")

sys.exit(0)
