# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Unit tests for tools/check_plan_services.py."""

import contextlib
import io
import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import check_plan_services

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_SCRIPT_PATH = _REPO_ROOT / "tools" / "check_plan_services.py"


def _make_service_change(
    address: str,
    actions: list[str],
    service: str | None = "compute.googleapis.com",
    project: str | None = "my-project",
    service_unknown: bool = False,
    project_unknown: bool = False,
    resource_type: str = "google_project_service",
    mode: str = "managed",
) -> dict:
    """Builds a minimal Terraform resource_changes entry for tests."""
    after: dict | None = {}
    after_unknown: dict = {}
    if actions == ["delete"]:
        after = None
    else:
        if project is not None and not project_unknown:
            after["project"] = project
        if project_unknown:
            after_unknown["project"] = True
        if service is not None and not service_unknown:
            after["service"] = service
        if service_unknown:
            after_unknown["service"] = True
    return {
        "address": address,
        "mode": mode,
        "type": resource_type,
        "name": "project_services",
        "change": {
            "actions": actions,
            "before": None,
            "after": after,
            "after_unknown": after_unknown,
        },
    }


def _run_main(argv: list[str]) -> tuple[int, str, str]:
    """Invokes check_plan_services.main and captures stdout and stderr."""
    stdout = io.StringIO()
    stderr = io.StringIO()
    with (
        contextlib.redirect_stdout(stdout),
        contextlib.redirect_stderr(stderr),
    ):
        rc = check_plan_services.main(argv)
    return rc, stdout.getvalue(), stderr.getvalue()


class TestCheckPlanServices(unittest.TestCase):
    def setUp(self):
        self._tmpdir = tempfile.TemporaryDirectory()
        self.tmp = pathlib.Path(self._tmpdir.name)

    def tearDown(self):
        self._tmpdir.cleanup()

    def _write_json(self, name: str, payload: object) -> pathlib.Path:
        path = self.tmp / name
        path.write_text(json.dumps(payload), encoding="utf-8")
        return path

    def _write_text(self, name: str, content: str) -> pathlib.Path:
        path = self.tmp / name
        path.write_text(content, encoding="utf-8")
        return path

    def test_script_is_executable(self):
        mode = os.stat(_SCRIPT_PATH).st_mode
        self.assertTrue(bool(mode & stat.S_IXUSR))

    def test_allowed_create_passes_text_and_json(self):
        policy = self._write_text(
            "allowlist.yaml",
            (
                "gcp.restrictServiceUsage:\n"
                "  rules:\n"
                "    - allow:\n"
                "        values:\n"
                "          - in:compute.googleapis.com\n"
                "          - service:storage.googleapis.com\n"
            ),
        )
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        'module.proj.google_project_service.s["compute"]',
                        ["create"],
                        service="compute.googleapis.com",
                        project="demo-project",
                    ),
                    _make_service_change(
                        'module.proj.google_project_service.s["storage"]',
                        ["update"],
                        service="storage.googleapis.com",
                        project="demo-project",
                    ),
                ],
            },
        )

        rc_text, out_text, err_text = _run_main(
            [str(plan), "--allowlist-yaml", str(policy)]
        )
        self.assertEqual(rc_text, 0)
        self.assertEqual(err_text, "")
        self.assertIn(
            "PASS: checked 2 planned service enablement(s)",
            out_text,
        )

        rc_json, out_json, err_json = _run_main(
            [str(plan), "--allowlist-yaml", str(policy), "--format", "json"]
        )
        self.assertEqual(rc_json, 0)
        self.assertEqual(err_json, "")
        parsed = json.loads(out_json)
        self.assertEqual(parsed["status"], "pass")
        self.assertEqual(parsed["checked_count"], 2)
        self.assertEqual(parsed["violation_count"], 0)
        self.assertEqual(parsed["violations"], [])

    def test_disallowed_service_fails_with_address_and_service(self):
        allowlist = self._write_text(
            "allowlist.txt",
            "compute.googleapis.com\nbigquery.googleapis.com\n",
        )
        bad_addr = (
            "module.billing.google_project_service.project_services"
            '["bigquerydatatransfer.googleapis.com"]'
        )
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        bad_addr,
                        ["create"],
                        service="bigquerydatatransfer.googleapis.com",
                        project="my-billing-project",
                    )
                ],
            },
        )

        rc_text, out_text, err_text = _run_main(
            [str(plan), "--allowlist-file", str(allowlist)]
        )
        self.assertEqual(rc_text, 1)
        self.assertEqual(err_text, "")
        self.assertIn("FAIL:", out_text)
        self.assertIn(bad_addr, out_text)
        self.assertIn("bigquerydatatransfer.googleapis.com", out_text)
        self.assertIn("my-billing-project", out_text)
        self.assertIn("action=create", out_text)
        self.assertIn("Remediation:", out_text)

        rc_json, out_json, _ = _run_main(
            [
                str(plan),
                "--allowlist-file",
                str(allowlist),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc_json, 1)
        parsed = json.loads(out_json)
        self.assertEqual(parsed["status"], "fail")
        self.assertEqual(parsed["violation_count"], 1)
        self.assertEqual(
            parsed["violations"],
            [
                {
                    "address": bad_addr,
                    "project": "my-billing-project",
                    "service": "bigquerydatatransfer.googleapis.com",
                    "action": "create",
                    "reason": "not_in_allowlist",
                }
            ],
        )

    def test_delete_and_noop_actions_are_ignored(self):
        allowlist = self._write_text("allow.txt", "compute.googleapis.com\n")
        noop_addr = "google_project_service.legacy"
        delete_addr = "google_project_service.removing"
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        noop_addr,
                        ["no-op"],
                        service="bigquerydatatransfer.googleapis.com",
                    ),
                    _make_service_change(
                        delete_addr,
                        ["delete"],
                        service="bigquerydatatransfer.googleapis.com",
                    ),
                    _make_service_change(
                        "data.google_project_service.ignored_data",
                        ["read"],
                        service="bigquerydatatransfer.googleapis.com",
                        mode="data",
                    ),
                ],
                # Include the no-op resource in planned_values to verify it is
                # not re-flagged when resource_changes marks it no-op.
                "planned_values": {
                    "root_module": {
                        "resources": [
                            {
                                "address": noop_addr,
                                "mode": "managed",
                                "type": "google_project_service",
                                "name": "legacy",
                                "values": {
                                    "project": "my-project",
                                    "service": (
                                        "bigquerydatatransfer.googleapis.com"
                                    ),
                                },
                            }
                        ]
                    }
                },
            },
        )

        rc, out, err = _run_main(
            [str(plan), "--allowlist-file", str(allowlist), "--format", "json"]
        )
        self.assertEqual(rc, 0)
        self.assertEqual(err, "")
        parsed = json.loads(out)
        self.assertEqual(parsed["checked_count"], 0)
        self.assertEqual(parsed["violation_count"], 0)

    def test_replace_actions_are_checked(self):
        allowlist = self._write_text("allow.txt", "compute.googleapis.com\n")
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.replace_cd",
                        ["create", "delete"],
                        service="bigquerydatatransfer.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.replace_dc",
                        ["delete", "create"],
                        service="cloudscheduler.googleapis.com",
                    ),
                ],
            },
        )

        rc, out, _ = _run_main(
            [str(plan), "--allowlist-file", str(allowlist), "--format", "json"]
        )
        self.assertEqual(rc, 1)
        parsed = json.loads(out)
        self.assertEqual(parsed["violation_count"], 2)
        actions_by_addr = {
            v["address"]: v["action"] for v in parsed["violations"]
        }
        self.assertEqual(
            actions_by_addr,
            {
                "google_project_service.replace_cd": "create,delete",
                "google_project_service.replace_dc": "delete,create",
            },
        )

    def test_unknown_service_fails_closed_and_allows_opt_out(self):
        allowlist = self._write_text("allow.txt", "compute.googleapis.com\n")
        unknown_addr = "module.app.google_project_service.dynamic"
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        unknown_addr,
                        ["create"],
                        service=None,
                        project=None,
                        service_unknown=True,
                        project_unknown=True,
                    )
                ],
            },
        )

        rc_fail, out_fail, _ = _run_main(
            [str(plan), "--allowlist-file", str(allowlist), "--format", "json"]
        )
        self.assertEqual(rc_fail, 1)
        parsed_fail = json.loads(out_fail)
        self.assertEqual(
            parsed_fail["violations"],
            [
                {
                    "address": unknown_addr,
                    "project": None,
                    "service": None,
                    "action": "create",
                    "reason": "unknown_service",
                }
            ],
        )

        rc_fail_text, out_fail_text, _ = _run_main(
            [str(plan), "--allowlist-file", str(allowlist)]
        )
        self.assertEqual(rc_fail_text, 1)
        self.assertIn("service=<unknown>", out_fail_text)
        self.assertIn("project=<unknown>", out_fail_text)
        self.assertIn("--allow-unknown", out_fail_text)

        rc_pass, out_pass, _ = _run_main(
            [
                str(plan),
                "--allowlist-file",
                str(allowlist),
                "--allow-unknown",
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc_pass, 0)
        parsed_pass = json.loads(out_pass)
        self.assertEqual(parsed_pass["status"], "pass")
        self.assertEqual(parsed_pass["violation_count"], 0)
        self.assertEqual(len(parsed_pass["skipped_unknown"]), 1)
        self.assertEqual(
            parsed_pass["skipped_unknown"][0]["address"], unknown_addr
        )

    def test_multiple_allowlist_sources_and_formats(self):
        org_policy_yaml = self._write_text(
            "org_policy.yaml",
            (
                "---\n"
                "gcp.detailedAuditLoggingMode:\n"
                "  rules:\n"
                "    - enforce: true\n"
                "gcp.restrictServiceUsage:\n"
                "  inherit_from_parent: false\n"
                "  rules:\n"
                "    - allow:\n"
                "        values:\n"
                "          - in:compute.googleapis.com\n"
                "          - service:storage.googleapis.com\n"
                "          - in:service:KMS.googleapis.com\n"
                "          - bigquerydatatransfer.googleapis.com\n"
                "    - deny:\n"
                "        values:\n"
                "          - bigquerydatatransfer.googleapis.com\n"
            ),
        )
        plain_yaml = self._write_text(
            "extra.yaml",
            ("- pubsub.googleapis.com\n- service:bigquery.googleapis.com\n"),
        )
        plain_file = self._write_text(
            "exceptions.txt",
            (
                "# Management APIs\n"
                "\n"
                "   serviceusage.googleapis.com  # inline comment\n"
                "in:logging.googleapis.com\n"
            ),
        )
        gcloud_yaml = self._write_text(
            "gcloud_describe.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "spec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:secretmanager.googleapis.com\n"
            ),
        )

        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.s1",
                        ["create"],
                        service="compute.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s2",
                        ["create"],
                        service="storage.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s3",
                        ["create"],
                        service="kms.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s4",
                        ["create"],
                        service="pubsub.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s5",
                        ["create"],
                        service="bigquery.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s6",
                        ["create"],
                        service="serviceusage.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s7",
                        ["create"],
                        service="logging.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.s8",
                        ["create"],
                        service="secretmanager.googleapis.com",
                    ),
                ],
            },
        )

        rc, out, err = _run_main(
            [
                str(plan),
                "--allowlist-yaml",
                str(org_policy_yaml),
                "--allowlist-yaml",
                str(plain_yaml),
                "--allowlist-yaml",
                str(gcloud_yaml),
                "--allowlist-file",
                str(plain_file),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc, 0, err)
        parsed = json.loads(out)
        self.assertEqual(parsed["checked_count"], 8)
        self.assertEqual(parsed["violation_count"], 0)

        # Confirm deny.values inside org_policy.yaml subtracted bqdt.
        loaded = check_plan_services.load_allowlist_yaml(org_policy_yaml)
        self.assertNotIn("bigquerydatatransfer.googleapis.com", loaded)
        self.assertIn("kms.googleapis.com", loaded)

    def test_denylist_overrides_allowlist_and_works_standalone(self):
        allowlist = self._write_text(
            "allow.txt",
            "compute.googleapis.com\nbigquerydatatransfer.googleapis.com\n",
        )
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.bqdt",
                        ["create"],
                        service="bigquerydatatransfer.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.compute",
                        ["create"],
                        service="compute.googleapis.com",
                    ),
                ],
            },
        )

        rc_override, out_override, _ = _run_main(
            [
                str(plan),
                "--allowlist-file",
                str(allowlist),
                "--denylist",
                "bigquerydatatransfer.googleapis.com",
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc_override, 1)
        parsed = json.loads(out_override)
        self.assertEqual(parsed["violation_count"], 1)
        self.assertEqual(parsed["violations"][0]["reason"], "denylisted")
        self.assertEqual(
            parsed["violations"][0]["service"],
            "bigquerydatatransfer.googleapis.com",
        )

        # Denylist-only mode passes when no denylisted API is requested.
        rc_standalone, out_standalone, _ = _run_main(
            [
                str(plan),
                "--denylist",
                "cloudfunctions.googleapis.com",
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc_standalone, 0)
        self.assertEqual(json.loads(out_standalone)["violation_count"], 0)

    def test_nested_child_modules_and_plural_project_services(self):
        allowlist = self._write_text(
            "allow.txt",
            "compute.googleapis.com\nstorage.googleapis.com\n",
        )
        nested_resources = [
            {
                "address": (
                    "module.env.module.tenant.google_project_service.bad"
                ),
                "mode": "managed",
                "type": "google_project_service",
                "name": "bad",
                "values": {
                    "project": "tenant-proj",
                    "service": "cloudids.googleapis.com",
                },
            },
            {
                "address": (
                    "module.env.module.tenant.google_project_service.ok"
                ),
                "mode": "managed",
                "type": "google_project_service",
                "name": "ok",
                "values": {
                    "project": "tenant-proj",
                    "service": "storage.googleapis.com",
                },
            },
        ]
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    {
                        "address": "module.batch.google_project_services.apis",
                        "mode": "managed",
                        "type": "google_project_services",
                        "name": "apis",
                        "change": {
                            "actions": ["create"],
                            "after": {
                                "project": "batch-proj",
                                "services": [
                                    "compute.googleapis.com",
                                    "bigquerydatatransfer.googleapis.com",
                                    None,
                                ],
                            },
                            "after_unknown": {
                                "services": [False, False, True],
                            },
                        },
                    }
                ],
                "planned_values": {
                    "root_module": {
                        "resources": [],
                        "child_modules": [
                            {
                                "address": "module.env",
                                "resources": [],
                                "child_modules": [
                                    {
                                        "address": "module.env.module.tenant",
                                        "resources": nested_resources,
                                    }
                                ],
                            }
                        ],
                    }
                },
            },
        )

        rc, out, _ = _run_main(
            [str(plan), "--allowlist-file", str(allowlist), "--format", "json"]
        )
        self.assertEqual(rc, 1)
        parsed = json.loads(out)
        self.assertEqual(parsed["checked_count"], 5)
        self.assertEqual(parsed["violation_count"], 3)
        reasons = {
            (v["address"], v["service"], v["reason"])
            for v in parsed["violations"]
        }
        self.assertEqual(
            reasons,
            {
                (
                    "module.batch.google_project_services.apis",
                    "bigquerydatatransfer.googleapis.com",
                    "not_in_allowlist",
                ),
                (
                    "module.batch.google_project_services.apis",
                    None,
                    "unknown_service",
                ),
                (
                    "module.env.module.tenant.google_project_service.bad",
                    "cloudids.googleapis.com",
                    "not_in_allowlist",
                ),
            },
        )

    def test_warn_ungoverned_and_custom_ungoverned_file(self):
        allowlist = self._write_text(
            "allow.txt",
            (
                "compute.googleapis.com\n"
                "serviceusage.googleapis.com\n"
                "custommgmt.googleapis.com\n"
            ),
        )
        ungoverned_file = self._write_text(
            "ungoverned.txt",
            "# Extra ungoverned API\ncustommgmt.googleapis.com\n",
        )
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.compute",
                        ["create"],
                        service="compute.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.serviceusage",
                        ["create"],
                        service="serviceusage.googleapis.com",
                    ),
                    _make_service_change(
                        "google_project_service.custommgmt",
                        ["create"],
                        service="custommgmt.googleapis.com",
                    ),
                ],
            },
        )

        # Without --warn-ungoverned, no warnings emitted.
        rc_quiet, out_quiet, _ = _run_main(
            [str(plan), "--allowlist-file", str(allowlist), "--format", "json"]
        )
        self.assertEqual(rc_quiet, 0)
        self.assertEqual(json.loads(out_quiet)["warning_count"], 0)

        # With --warn-ungoverned, built-in serviceusage is highlighted.
        rc_warn, out_warn, _ = _run_main(
            [
                str(plan),
                "--allowlist-file",
                str(allowlist),
                "--warn-ungoverned",
            ]
        )
        self.assertEqual(rc_warn, 0)
        self.assertIn("PASS:", out_warn)
        self.assertIn(
            "Warnings (not governed by gcp.restrictServiceUsage):",
            out_warn,
        )
        self.assertIn("serviceusage.googleapis.com", out_warn)
        self.assertNotIn("custommgmt.googleapis.com", out_warn)

        # With --ungoverned-file, both built-in and custom APIs warn.
        rc_file, out_file, _ = _run_main(
            [
                str(plan),
                "--allowlist-file",
                str(allowlist),
                "--ungoverned-file",
                str(ungoverned_file),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc_file, 0)
        parsed = json.loads(out_file)
        self.assertEqual(parsed["warning_count"], 2)
        warned_services = {w["service"] for w in parsed["warnings"]}
        self.assertEqual(
            warned_services,
            {"serviceusage.googleapis.com", "custommgmt.googleapis.com"},
        )

    def test_error_conditions_return_exit_code_2(self):
        allowlist = self._write_text("allow.txt", "compute.googleapis.com\n")
        bad_json = self._write_text("bad.json", "{not valid json")
        non_plan_json = self._write_json("unrelated.json", {"hello": "world"})
        bad_yaml = self._write_text("bad.yaml", "gcp.restrictServiceUsage: [")
        allow_all_yaml = self._write_text(
            "allow_all.yaml",
            (
                "gcp.restrictServiceUsage:\n"
                "  rules:\n"
                "    - allow:\n"
                "        all: true\n"
            ),
        )
        unrelated_yaml = self._write_text(
            "other.yaml",
            "gcp.detailedAuditLoggingMode:\n  rules:\n    - enforce: true\n",
        )
        valid_plan = self._write_json(
            "valid.json",
            {"format_version": "1.2", "resource_changes": []},
        )

        cases = [
            # Malformed plan JSON.
            [str(bad_json), "--allowlist-file", str(allowlist)],
            # Unrelated JSON object.
            [str(non_plan_json), "--allowlist-file", str(allowlist)],
            # Missing plan file.
            [
                str(self.tmp / "missing.json"),
                "--allowlist-file",
                str(allowlist),
            ],
            # Missing allowlist file.
            [
                str(valid_plan),
                "--allowlist-file",
                str(self.tmp / "missing.txt"),
            ],
            # Directory instead of file.
            [str(self.tmp), "--allowlist-file", str(allowlist)],
            # Malformed YAML.
            [str(valid_plan), "--allowlist-yaml", str(bad_yaml)],
            # Permissive allow.all=true policy rejected fail-closed.
            [str(valid_plan), "--allowlist-yaml", str(allow_all_yaml)],
            # YAML without restrictServiceUsage or list rejected fail-closed.
            [str(valid_plan), "--allowlist-yaml", str(unrelated_yaml)],
            # Neither allowlist nor denylist supplied.
            [str(valid_plan)],
        ]

        for argv in cases:
            with self.subTest(argv=argv):
                rc, out, err = _run_main(argv)
                self.assertEqual(rc, 2)
                self.assertEqual(out, "")
                self.assertIn("Error:", err)

    def test_stdin_plan_input_and_subprocess_cli(self):
        allowlist = self._write_text("allow.txt", "compute.googleapis.com\n")
        plan_payload = json.dumps(
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.ok",
                        ["create"],
                        service="compute.googleapis.com",
                    )
                ],
            }
        )

        with mock.patch.object(sys, "stdin", io.StringIO(plan_payload)):
            rc, out, err = _run_main(
                ["-", "--allowlist-file", str(allowlist), "--format", "json"]
            )
        self.assertEqual(rc, 0)
        self.assertEqual(err, "")
        self.assertEqual(json.loads(out)["status"], "pass")

        proc = subprocess.run(
            [
                sys.executable,
                str(_SCRIPT_PATH),
                "-",
                "--allowlist-file",
                str(allowlist),
                "--format",
                "json",
            ],
            input=plan_payload,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(json.loads(proc.stdout)["checked_count"], 1)

    def test_plural_unknown_all_dedup_and_dry_run_yaml(self):
        dry_run_yaml = self._write_text(
            "dry_run.yaml",
            (
                "dry_run:gcp.restrictServiceUsage:\n"
                "  rules:\n"
                "    - allow:\n"
                "        values:\n"
                "          - compute.googleapis.com\n"
            ),
        )
        deny_all_yaml = self._write_text(
            "deny_all.yaml",
            (
                "gcp.restrictServiceUsage:\n"
                "  rules:\n"
                "    - deny:\n"
                "        all: true\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(deny_all_yaml),
            set(),
        )

        dup_addr = "google_project_service.compute"
        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        dup_addr,
                        ["create"],
                        service="compute.googleapis.com",
                    ),
                    {
                        "address": "google_project_services.dynamic_all",
                        "mode": "managed",
                        "type": "google_project_services",
                        "name": "dynamic_all",
                        "change": {
                            "actions": ["create"],
                            "after": {"project": "my-project"},
                            "after_unknown": {"services": True},
                        },
                    },
                ],
                "planned_values": {
                    "root_module": {
                        "resources": [
                            {
                                "address": dup_addr,
                                "mode": "managed",
                                "type": "google_project_service",
                                "name": "compute",
                                "values": {
                                    "project": "my-project",
                                    "service": "compute.googleapis.com",
                                },
                            }
                        ]
                    }
                },
            },
        )

        rc, out, _ = _run_main(
            [
                str(plan),
                "--allowlist-yaml",
                str(dry_run_yaml),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc, 1)
        parsed = json.loads(out)
        # dup_addr is counted once (deduplicated) plus dynamic_all = 2.
        self.assertEqual(parsed["checked_count"], 2)
        self.assertEqual(parsed["violation_count"], 1)
        self.assertEqual(
            parsed["violations"][0]["address"],
            "google_project_services.dynamic_all",
        )
        self.assertEqual(parsed["violations"][0]["reason"], "unknown_service")

    def test_gcloud_spec_unconditional_deny_all_fails_closed(self):
        gcloud_yaml = self._write_text(
            "gcloud_deny_all.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "spec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:compute.googleapis.com\n"
                "    - denyAll: true\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(gcloud_yaml),
            set(),
        )

        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.compute",
                        ["create"],
                        service="compute.googleapis.com",
                    )
                ],
            },
        )
        rc, out, err = _run_main(
            [
                str(plan),
                "--allowlist-yaml",
                str(gcloud_yaml),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc, 1)
        self.assertEqual(err, "")
        parsed = json.loads(out)
        self.assertEqual(parsed["status"], "fail")
        self.assertEqual(parsed["violation_count"], 1)
        self.assertEqual(
            parsed["violations"][0]["service"], "compute.googleapis.com"
        )
        self.assertEqual(parsed["violations"][0]["reason"], "not_in_allowlist")

    def test_gcloud_spec_conditional_deny_all_preserves_allowed_values(self):
        gcloud_yaml = self._write_text(
            "gcloud_conditional_deny_all.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "spec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:compute.googleapis.com\n"
                "    - condition:\n"
                "        expression: >-\n"
                "          resource.matchTag('123456789012/env',\n"
                "            'restricted')\n"
                "        title: Restrict tagged projects\n"
                "      denyAll: true\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(gcloud_yaml),
            {"compute.googleapis.com"},
        )

        plan = self._write_json(
            "plan.json",
            {
                "format_version": "1.2",
                "resource_changes": [
                    _make_service_change(
                        "google_project_service.compute",
                        ["create"],
                        service="compute.googleapis.com",
                    )
                ],
            },
        )
        rc, out, err = _run_main(
            [
                str(plan),
                "--allowlist-yaml",
                str(gcloud_yaml),
                "--format",
                "json",
            ]
        )
        self.assertEqual(rc, 0)
        self.assertEqual(err, "")
        parsed = json.loads(out)
        self.assertEqual(parsed["status"], "pass")
        self.assertEqual(parsed["violation_count"], 0)

    def test_empty_or_null_condition_and_string_true_fail_closed(self):
        for label, cond_yaml, deny_val in [
            ("null_cond", "condition: null\n      ", "true"),
            ("empty_cond", "condition: {}\n      ", "true"),
            (
                "empty_expr",
                "condition:\n        expression: ''\n      ",
                "true",
            ),
            ("string_true", "", '"true"'),
        ]:
            gcloud_yaml = self._write_text(
                f"gcloud_{label}.yaml",
                (
                    "name: folders/123456789012/policies/"
                    "gcp.restrictServiceUsage\n"
                    "spec:\n"
                    "  rules:\n"
                    "    - values:\n"
                    "        allowedValues:\n"
                    "          - in:compute.googleapis.com\n"
                    f"    - {cond_yaml}denyAll: {deny_val}\n"
                ),
            )
            self.assertEqual(
                check_plan_services.load_allowlist_yaml(gcloud_yaml),
                set(),
                msg=label,
            )

        policy_yaml = self._write_text(
            "policy_empty_cond.yaml",
            (
                "gcp.restrictServiceUsage:\n"
                "  rules:\n"
                "    - allow:\n"
                "        values:\n"
                "          - compute.googleapis.com\n"
                "    - condition: {}\n"
                "      deny:\n"
                '        all: "true"\n'
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(policy_yaml),
            set(),
        )

    def test_allow_all_condition_and_string_true_handling(self):
        for label, body in [
            (
                "unconditional_string_true",
                (
                    "name: folders/123456789012/policies/"
                    "gcp.restrictServiceUsage\n"
                    "spec:\n"
                    "  rules:\n"
                    '    - allowAll: "true"\n'
                    "      condition: null\n"
                ),
            ),
            (
                "unconditional_empty_cond",
                (
                    "name: folders/123456789012/policies/"
                    "gcp.restrictServiceUsage\n"
                    "spec:\n"
                    "  rules:\n"
                    "    - allowAll: true\n"
                    "      condition: {}\n"
                ),
            ),
        ]:
            path = self._write_text(f"allow_all_{label}.yaml", body)
            with self.assertRaises(check_plan_services.PlanGateError):
                check_plan_services.load_allowlist_yaml(path)

        conditional_allow = self._write_text(
            "conditional_allow_all.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "spec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:compute.googleapis.com\n"
                "    - condition:\n"
                "        expression: resource.matchTag('123456789012/env',"
                " 'exempt')\n"
                "      allowAll: true\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(conditional_allow),
            {"compute.googleapis.com"},
        )

    def test_gcloud_dry_run_spec_fallback_and_precedence(self):
        dry_run_only = self._write_text(
            "gcloud_dry_run_only.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "dryRunSpec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:storage.googleapis.com\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(dry_run_only),
            {"storage.googleapis.com"},
        )

        both_specs = self._write_text(
            "gcloud_both_specs.yaml",
            (
                "name: folders/123456789012/policies/"
                "gcp.restrictServiceUsage\n"
                "spec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:compute.googleapis.com\n"
                "dryRunSpec:\n"
                "  rules:\n"
                "    - values:\n"
                "        allowedValues:\n"
                "          - in:storage.googleapis.com\n"
            ),
        )
        self.assertEqual(
            check_plan_services.load_allowlist_yaml(both_specs),
            {"compute.googleapis.com"},
        )


if __name__ == "__main__":
    unittest.main()
