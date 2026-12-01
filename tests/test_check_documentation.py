# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Unit tests for tools/check_documentation.py."""

import os
import pathlib
import tempfile
import unittest
import unittest.mock as mock

import check_documentation
from click.testing import CliRunner


class TestCheckDocumentation(unittest.TestCase):
    """Validates README, TFDOC, and TOC enforcement in check_documentation."""

    def test_missing_readme_in_tf_dir(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            bp = root / "blueprints" / "sample"
            bp.mkdir(parents=True)
            (bp / "main.tf").write_text("# tf\n", encoding="utf-8")

            with mock.patch.object(check_documentation, "BASEDIR", root):
                results = list(check_documentation._check_dir("blueprints"))

            self.assertEqual(len(results), 1)
            self.assertEqual(results[0][0], "blueprints/sample/README.md")
            self.assertEqual(
                results[0][1], check_documentation.State.FAIL_MISSING_README
            )

    def test_missing_tfdoc_in_blueprint_vs_tf_docs_in_module(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            bp = root / "blueprints" / "no-tfdoc"
            bp.mkdir(parents=True)
            (bp / "main.tf").write_text("# tf\n", encoding="utf-8")
            (bp / "README.md").write_text("# Sample\n", encoding="utf-8")

            mod = root / "modules" / "legacy"
            mod.mkdir(parents=True)
            (mod / "main.tf").write_text("# tf\n", encoding="utf-8")
            (mod / "README.md").write_text(
                "# Legacy\n\n<!-- BEGIN_TF_DOCS -->\n<!-- END_TF_DOCS -->\n",
                encoding="utf-8",
            )

            with mock.patch.object(check_documentation, "BASEDIR", root):
                bp_results = list(check_documentation._check_dir("blueprints"))
                mod_results = list(check_documentation._check_dir("modules"))

            self.assertEqual(
                bp_results[0][1], check_documentation.State.FAIL_MISSING_TFDOC
            )
            self.assertEqual(mod_results, [])

    def test_malformed_and_duplicate_markers(self):
        cases = {
            "duplicate_tfdoc": (
                "# Sample\n\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n"
            ),
            "mismatched_end_toc": (
                "# Sample\n\n<!-- BEGIN TFDOC -->\n<!-- END TOC -->\n"
            ),
            "legacy_toc_tag": (
                "# Sample\n\n<!-- TOC -->\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n"
            ),
            "triple_dash_end_toc": (
                "# Sample\n\n<!-- BEGIN TOC -->\n<!--- END TOC -->\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n"
            ),
            "start_toc_tag": (
                "# Sample\n\n<!-- START TOC -->\n<!-- END TOC -->\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n"
            ),
        }
        for name, readme_text in cases.items():
            with (
                self.subTest(case=name),
                tempfile.TemporaryDirectory() as td,
            ):
                root = pathlib.Path(td)
                bp = root / "blueprints" / name
                bp.mkdir(parents=True)
                (bp / "main.tf").write_text("# tf\n", encoding="utf-8")
                (bp / "README.md").write_text(readme_text, encoding="utf-8")
                with mock.patch.object(check_documentation, "BASEDIR", root):
                    results = list(check_documentation._check_dir("blueprints"))
                self.assertEqual(len(results), 1)
                self.assertEqual(
                    results[0][1],
                    check_documentation.State.FAIL_MALFORMED_MARKERS,
                )

    def test_tfdoc_opts_allowed_and_docs_toc_checked(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            bp = root / "blueprints" / "gitlab"
            bp.mkdir(parents=True)
            (bp / "main.tf").write_text("# tf\n", encoding="utf-8")
            (bp / "README.md").write_text(
                "# Title\n\n<!-- TFDOC OPTS files:1 show_extra:1 -->\n"
                "<!-- BEGIN TFDOC -->\n\n"
                "## Files\n\n"
                "| name | description |\n"
                "|---|---|\n"
                "| [main.tf](./main.tf) | Module-level locals and resources."
                " |\n\n"
                "<!-- END TFDOC -->\n",
                encoding="utf-8",
            )

            link_parent = root / "blueprints" / "fedramp-high"
            link_parent.mkdir(parents=True)
            os.symlink(bp, link_parent / "gitlab")

            docs = root / "docs"
            docs.mkdir()
            (docs / "guide.md").write_text(
                "# Guide\n\n<!-- BEGIN TOC -->\n<!-- END TOC -->\n\n"
                "## Overview\n",
                encoding="utf-8",
            )

            runner = CliRunner()
            with mock.patch.object(check_documentation, "BASEDIR", root):
                res_bp = runner.invoke(
                    check_documentation.main,
                    ["--no-show-summary", "blueprints"],
                )
                self.assertEqual(res_bp.exit_code, 0, res_bp.output)

                res_docs = runner.invoke(
                    check_documentation.main, ["--no-show-summary", "docs"]
                )
                self.assertNotEqual(res_docs.exit_code, 0)
                self.assertIn("docs/guide.md", res_docs.output)

    def test_legacy_gitlab_toc_exemption(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            bp = root / "blueprints" / "third-party-solutions" / "gitlab"
            bp.mkdir(parents=True)
            (bp / "main.tf").write_text("# tf\n", encoding="utf-8")
            (bp / "README.md").write_text(
                "# Gitlab\n\n<!-- TOC -->\n* [Gitlab](#gitlab)\n"
                "<!-- TOC -->\n\n<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n",
                encoding="utf-8",
            )
            with mock.patch.object(check_documentation, "BASEDIR", root):
                results = list(check_documentation._check_dir("blueprints"))
            self.assertEqual(len(results), 1)
            self.assertEqual(results[0][1], check_documentation.State.OK)

            (bp / "README.md").write_text(
                "# Gitlab\n\n<!-- TOC -->\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n",
                encoding="utf-8",
            )
            with mock.patch.object(check_documentation, "BASEDIR", root):
                results = list(check_documentation._check_dir("blueprints"))
            self.assertEqual(len(results), 1)
            self.assertEqual(
                results[0][1],
                check_documentation.State.FAIL_MALFORMED_MARKERS,
            )

    def test_stale_tfdoc_exemption_scoped_to_artifact_registry(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)

            # Exempted unmodified upstream-vendored CFF module (#660):
            # stale TFDOC table is exempted; TOC/vars checks stay active.
            ar_mod = root / "modules" / "artifact-registry"
            ar_mod.mkdir(parents=True)
            (ar_mod / "variables.tf").write_text(
                'variable "project_id" {\n'
                '  description = "Project ID."\n'
                "  type        = string\n"
                "}\n",
                encoding="utf-8",
            )
            (ar_mod / "README.md").write_text(
                "# Artifact Registry\n\n"
                "<!-- BEGIN TOC -->\n"
                "- [Variables](#variables)\n"
                "<!-- END TOC -->\n\n"
                "<!-- BEGIN TFDOC -->\n"
                "## Variables\n\n"
                "| stale |\n"
                "<!-- END TFDOC -->\n",
                encoding="utf-8",
            )

            # Synced CFF module with local modifications MUST still be checked.
            proj_mod = root / "modules" / "project"
            proj_mod.mkdir(parents=True)
            (proj_mod / "main.tf").write_text("# tf\n", encoding="utf-8")
            (proj_mod / "versions.tf").write_text(
                'terraform {\n  provider_meta "google" {\n'
                '    module_name = "google-pso-tool/'
                'cloud-foundation-fabric/modules/project:v60.0.0-tf"\n'
                "  }\n}\n",
                encoding="utf-8",
            )
            (proj_mod / "README.md").write_text(
                "# Project\n\n<!-- BEGIN TFDOC -->\n"
                "stale\n<!-- END TFDOC -->\n",
                encoding="utf-8",
            )

            # -se fork and Stellar-only modules MUST also be checked.
            se_mod = root / "modules" / "spanner-instance-se"
            se_mod.mkdir(parents=True)
            (se_mod / "main.tf").write_text("# tf\n", encoding="utf-8")
            (se_mod / "README.md").write_text(
                "# Spanner SE\n", encoding="utf-8"
            )

            with mock.patch.object(check_documentation, "BASEDIR", root):
                results = list(check_documentation._check_dir("modules"))
                proj_direct = list(
                    check_documentation._check_dir("modules/project")
                )

            self.assertEqual(
                {rel: state for rel, state, _ in results},
                {
                    "modules/artifact-registry/README.md": (
                        check_documentation.State.OK
                    ),
                    "modules/project/README.md": (
                        check_documentation.State.FAIL_STALE_README
                    ),
                    "modules/spanner-instance-se/README.md": (
                        check_documentation.State.FAIL_MISSING_TFDOC
                    ),
                },
            )
            self.assertEqual(
                [(rel, state) for rel, state, _ in proj_direct],
                [
                    (
                        "modules/project/README.md",
                        check_documentation.State.FAIL_STALE_README,
                    )
                ],
            )

    def test_fenced_code_marker_examples_ignored_in_docs_and_readmes(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            docs = root / "docs"
            docs.mkdir()

            # Guide with fenced marker examples ONLY (no real markers).
            (docs / "marker-example-only.md").write_text(
                "# Authoring Guide\n\n"
                "Wrap generated sections as shown below:\n\n"
                "```markdown\n"
                "<!-- BEGIN TOC -->\n"
                "- [Example](#example)\n"
                "<!-- END TOC -->\n"
                "<!-- BEGIN TFDOC -->\n"
                "<!-- END TFDOC -->\n"
                "```\n",
                encoding="utf-8",
            )

            # Guide with fenced marker example BEFORE real TOC with backticks.
            (docs / "guide-with-toc.md").write_text(
                "# Guide\n\n"
                "```markdown\n"
                "<!-- BEGIN TOC -->\n"
                "- [Fake](#fake)\n"
                "<!-- END TOC -->\n"
                "```\n\n"
                "<!-- BEGIN TOC -->\n"
                "- [Using `tfdoc`](#using-tfdoc)\n"
                "<!-- END TOC -->\n\n"
                "## Using `tfdoc`\n",
                encoding="utf-8",
            )

            with mock.patch.object(check_documentation, "BASEDIR", root):
                results = list(check_documentation._check_dir("docs"))

            self.assertEqual(
                [(rel, state) for rel, state, _ in results],
                [("docs/guide-with-toc.md", check_documentation.State.OK)],
            )

    def test_github_toc_slugs_in_docs_and_legacy_cff_hyphens_in_modules(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            docs = root / "docs"
            docs.mkdir()
            (docs / "multi-enclave.md").write_text(
                "# Multi-enclave\n\n"
                "<!-- BEGIN TOC -->\n"
                "- [5. Enclave](#5-enclave)\n"
                "  - [Required Layer 0a / out-of-band handoff grants]"
                "(#required-layer-0a--out-of-band-handoff-grants)\n"
                "<!-- END TOC -->\n\n"
                "## 5. Enclave\n\n"
                "### Required Layer 0a / out-of-band handoff grants\n",
                encoding="utf-8",
            )

            mod = root / "modules" / "compute-mig"
            mod.mkdir(parents=True)
            (mod / "main.tf").write_text("# tf\n", encoding="utf-8")
            (mod / "README.md").write_text(
                "# MIG\n\n"
                "<!-- BEGIN TOC -->\n"
                "- [Stateful MIGs - MIG Config](#stateful-migs-mig-config)\n"
                "<!-- END TOC -->\n\n"
                "## Stateful MIGs - MIG Config\n\n"
                "<!-- BEGIN TFDOC -->\n<!-- END TFDOC -->\n",
                encoding="utf-8",
            )

            with mock.patch.object(check_documentation, "BASEDIR", root):
                doc_results = list(check_documentation._check_dir("docs"))
                mod_results = list(check_documentation._check_dir("modules"))

            self.assertEqual(
                [(rel, state) for rel, state, _ in doc_results],
                [("docs/multi-enclave.md", check_documentation.State.OK)],
            )
            self.assertEqual(
                [(rel, state) for rel, state, _ in mod_results],
                [
                    (
                        "modules/compute-mig/README.md",
                        check_documentation.State.OK,
                    )
                ],
            )


if __name__ == "__main__":
    unittest.main()
