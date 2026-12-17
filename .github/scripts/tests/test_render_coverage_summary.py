#!/usr/bin/env python3
#
# Copyright (c) 2026 Ping Identity Corporation. All rights reserved.
#
# This software may be modified and distributed under the terms
# of the MIT license. See the LICENSE file for details.
#

import importlib.util
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "render_coverage_summary.py"
SPEC = importlib.util.spec_from_file_location("render_coverage_summary", SCRIPT)
renderer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(renderer)


INVALID_LINE = '<line number="1" hits="1"/>'


def coverage_document(classes):
    return (
        '<?xml version="1.0" ?><coverage version="1"><packages>'
        f'{classes}</packages></coverage>'
    )


def source_class(filename, lines):
    return (
        f'<class filename="{filename}"><lines>{lines}</lines></class>'
    )


class CoverageSummaryTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.coverage_file = self.root / "cobertura.xml"
        self.metadata_file = self.root / "coverage-metadata.json"

    def tearDown(self):
        self.temporary_directory.cleanup()

    def render(self, classes, metadata=None):
        self.coverage_file.write_text(coverage_document(classes), encoding="utf-8")
        if metadata is not None:
            self.metadata_file.write_text(json.dumps(metadata), encoding="utf-8")
        return renderer.build_summary(self.coverage_file, self.metadata_file)

    def test_weighted_totals_and_module_percentages(self):
        summary = self.render(
            source_class(
                "Davinci/Davinci/Flow.swift",
                '<line number="1" hits="1"/>'
                '<line number="2" hits="0"/>'
                '<line number="3" hits="0"/>',
            )
            + source_class(
                "Oidc/Oidc/Client.swift",
                '<line number="10" hits="1"/><line number="11" hits="4"/>',
            )
            + source_class("Logger/Logger/Logger.swift", "")
            + source_class("SampleApps/PingExample/Ignored.swift", INVALID_LINE)
            + source_class("Oidc/OidcTests/Ignored.swift", INVALID_LINE)
        )

        self.assertIn("Overall line coverage: **60.0%** (3 / 5", summary)
        self.assertIn("| Davinci | 33.3% | 1 / 3 |", summary)
        self.assertIn("| Oidc | 100.0% | 2 / 2 |", summary)
        self.assertIn("| Logger | N/A | — |", summary)
        self.assertNotIn("SampleApps", summary)
        self.assertIn("BrowserStack tests are not included", summary)

    def test_only_module_table_is_inside_expander(self):
        summary = self.render(source_class("Oidc/Oidc/Client.swift", INVALID_LINE))
        details_start = summary.index("<details>")
        details_end = summary.index("</details>")

        self.assertIn("<summary>Expand for details</summary>", summary)
        self.assertLess(summary.index("Overall line coverage"), details_start)
        self.assertGreater(summary.index("| Module |"), details_start)
        self.assertLess(summary.index("| Module |"), details_end)
        self.assertGreater(summary.index("<sub>"), details_end)

    def test_duplicate_class_entries_do_not_double_count_lines(self):
        summary = self.render(
            source_class(
                "Davinci/Davinci/Flow.swift",
                '<line number="1" hits="0"/><line number="2" hits="0"/>',
            )
            + source_class(
                "Davinci/Davinci/Flow.swift",
                '<line number="1" hits="1"/><line number="2" hits="0"/>',
            )
        )

        self.assertIn("Overall line coverage: **50.0%** (1 / 2", summary)

    def test_unmeasured_recognize_is_not_reported_as_zero(self):
        summary = self.render(
            source_class("Oidc/Oidc/Client.swift", INVALID_LINE),
            {"recognize_measured": False},
        )

        self.assertIn("Overall line coverage: **100.0%** (1 / 1", summary)
        self.assertIn("| Recognize | N/A | — |", summary)
        self.assertIn("excluded from the totals", summary)

    def test_measured_recognize_reports_actual_coverage(self):
        summary = self.render(
            source_class("Oidc/Oidc/Client.swift", INVALID_LINE)
            + source_class(
                "Recognize/Recognize/Recognize.swift",
                '<line number="1" hits="0"/>',
            ),
            {"recognize_measured": True},
        )

        self.assertIn("Overall line coverage: **50.0%** (1 / 2", summary)
        self.assertIn("| Recognize | 0.0% | 0 / 1 |", summary)

    def test_absolute_and_dependency_paths_are_ignored(self):
        summary = self.render(
            source_class("Oidc/Oidc/Client.swift", INVALID_LINE)
            + source_class("/tmp/checkout/Other/Other/File.swift", INVALID_LINE)
            + source_class("SourcePackages/checkouts/Other/File.swift", INVALID_LINE)
        )

        self.assertIn("Overall line coverage: **100.0%** (1 / 1", summary)
        self.assertNotIn("| Other |", summary)

    def test_empty_production_coverage_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "No executable production Swift"):
            self.render(source_class("Logger/Logger/Logger.swift", ""))

    def test_invalid_metadata_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "recognize_measured"):
            self.render(
                source_class("Oidc/Oidc/Client.swift", INVALID_LINE),
                {"recognize_measured": "false"},
            )

    def test_malformed_xml_renders_unavailable_and_returns_failure(self):
        self.coverage_file.write_text("<coverage", encoding="utf-8")
        output = io.StringIO()
        with redirect_stdout(output):
            result = renderer.main([str(self.coverage_file)])

        self.assertEqual(result, 1)
        self.assertIn("Coverage summary unavailable", output.getvalue())


if __name__ == "__main__":
    unittest.main()
