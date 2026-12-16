#!/usr/bin/env python3
#
# Copyright (c) 2026 Ping Identity Corporation. All rights reserved.
#
# This software may be modified and distributed under the terms
# of the MIT license. See the LICENSE file for details.
#

"""Render whole-production Swift line coverage as a GitHub job-summary section."""

import argparse
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path, PurePosixPath


EXCLUDED_ROOTS = {
    ".build",
    "DerivedData",
    "PingTestHost",
    "SampleApps",
    "SourcePackages",
    "build",
}


def local_name(element):
    """Return an XML element's tag without its optional namespace."""
    return element.tag.rsplit("}", 1)[-1]


def production_path(filename):
    """Return a safe repository-relative production path, or None when excluded."""
    path = PurePosixPath(filename.replace("\\", "/"))
    if path.is_absolute() or path.suffix != ".swift" or not path.parts:
        return None
    if ".." in path.parts or path.parts[0] in EXCLUDED_ROOTS:
        return None
    if any(part.endswith("Tests") for part in path.parts[:-1]):
        return None
    return path


def module_coverage(coverage_file):
    """Aggregate unique executable lines by module and source file."""
    root = ET.parse(coverage_file).getroot()
    if local_name(root) != "coverage":
        raise ValueError("Not a Cobertura coverage document")

    modules = {}
    for element in root.iter():
        if local_name(element) != "class" or "filename" not in element.attrib:
            continue
        path = production_path(element.attrib["filename"].removeprefix("./"))
        if path is None:
            continue

        module = path.parts[0]
        files = modules.setdefault(module, {})
        lines = files.setdefault(str(path), {})
        for line in element.iter():
            if local_name(line) != "line":
                continue
            try:
                number = int(line.attrib["number"])
                hits = int(line.attrib["hits"])
            except (KeyError, ValueError) as error:
                raise ValueError(f"Invalid coverage line in {path}") from error
            if number < 1 or hits < 0:
                raise ValueError(f"Invalid coverage line in {path}")
            # A type can be split across class entries without representing new lines.
            lines[number] = max(lines.get(number, 0), hits)

    totals = {}
    for module, files in modules.items():
        covered = sum(
            1 for lines in files.values() for hits in lines.values() if hits > 0
        )
        executable = sum(len(lines) for lines in files.values())
        totals[module] = (covered, executable)
    return totals


def recognize_measured(metadata_file):
    """Read optional module-build metadata when the producer supplied it."""
    if metadata_file is None or not metadata_file.is_file():
        return None
    with metadata_file.open(encoding="utf-8") as source:
        metadata = json.load(source)
    measured = metadata.get("recognize_measured")
    if not isinstance(measured, bool):
        raise ValueError("recognize_measured must be a boolean in coverage metadata")
    return measured


def percentage(covered, executable):
    return f"{100.0 * covered / executable:.1f}%"


def build_summary(coverage_file, metadata_file=None):
    """Return the Markdown section for the supplied coverage and build metadata."""
    totals = module_coverage(coverage_file)
    recognize_available = recognize_measured(metadata_file)
    if recognize_available is False:
        # Fail-closed for this optional module: never turn unavailable data into 0%.
        totals.pop("Recognize", None)
        totals["Recognize"] = (0, 0)
    elif recognize_available is not None:
        totals.setdefault("Recognize", (0, 0))

    covered = sum(module[0] for module in totals.values())
    executable = sum(module[1] for module in totals.values())
    if executable == 0:
        raise ValueError("No executable production Swift coverage was found")

    lines = [
        "## Code coverage",
        "",
        (
            f"Overall line coverage: **{percentage(covered, executable)}** "
            f"({covered:,} / {executable:,} executable lines)"
        ),
        "",
        "<details>",
        "<summary>Expand for details</summary>",
        "",
        "| Module | Coverage | Covered / executable lines |",
        "|---|---:|---:|",
    ]
    for module in sorted(totals, key=str.casefold):
        module_covered, module_executable = totals[module]
        if module_executable:
            module_percentage = percentage(module_covered, module_executable)
            counts = f"{module_covered:,} / {module_executable:,}"
        else:
            module_percentage = "N/A"
            counts = "—"
        lines.append(f"| {module} | {module_percentage} | {counts} |")

    lines.extend([
        "",
        "</details>",
        "",
        (
            "<sub>Line coverage from the PingTestHost unit and simulator-integration "
            "tests. BrowserStack tests are not included.</sub>"
        ),
    ])
    if recognize_available is False:
        lines.extend([
            "",
            (
                "_Recognize was not included in this test build because registry "
                "credentials were unavailable. It is excluded from the totals._"
            ),
        ])
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("coverage_file", type=Path)
    parser.add_argument("--metadata", type=Path)
    args = parser.parse_args(argv)
    try:
        sys.stdout.write(build_summary(args.coverage_file, args.metadata))
    except (OSError, ValueError, ET.ParseError, json.JSONDecodeError) as error:
        message = " ".join(str(error).splitlines())
        sys.stdout.write(
            f"## Code coverage\n\n_Coverage summary unavailable: {message}_\n"
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
