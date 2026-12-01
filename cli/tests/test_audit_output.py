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

"""Tests for audit report rendering, the JSON schema, and file output."""

import datetime
import hashlib
import io
import json
import os

import pytest
from rich import console as rich_console

import audit_fakes
import conftest
from stellar_engine.audit import context
from stellar_engine.audit import model
from stellar_engine.audit import output
from stellar_engine.audit import redact
from stellar_engine.audit import runner

KEY = b"k" * 32
STAMP = "20261201T000000Z"


def _report(fake=None):
    options = context.Options(
        org_id=audit_fakes.ORG_ID,
        projects=(audit_fakes.PLATFORM_PROJECT,),
        log_days=7,
        workers=1,
    )
    return runner.run(
        fake or audit_fakes.FakeAuditApi(),
        options,
        [],
        now=lambda: datetime.datetime(2026, 12, 1, tzinfo=datetime.UTC),
    )


def _prepared(emails=True):
    return output.prepare(
        _report().to_dict(), redact.Redactor(emails=emails, key=KEY)
    )


def test_json_report_snapshot(snapshot):
    _, text = _prepared()
    assert json.loads(text) == snapshot


def test_json_schema_keys():
    document, _ = _prepared()
    assert list(document) == [
        "schema_version",
        "generated_at",
        "exit_code",
        "scope",
        "summary",
        "findings",
        "collectors",
    ]
    assert list(document["collectors"]) == [
        "hierarchy",
        "assured-workloads",
        "org-policy",
        "iam-deny",
        "vpc-sc",
        "inventory",
    ]
    for section in document["collectors"].values():
        assert set(section) == {"status", "errors", "warnings", "notes", "data"}
    assert "warnings" in document["summary"]
    for finding in document["findings"]:
        assert set(finding) == {
            "collector",
            "rule",
            "severity",
            "resource",
            "message",
            "remediation",
        }
    assert document["exit_code"] == 1


def test_redacted_report_has_no_user_email():
    _, text = _prepared(emails=True)
    assert "bob@example.com" not in text
    assert "alice@example.com" not in text
    assert "admins@example.com" in text
    _, plain = _prepared(emails=False)
    assert "bob@example.com" in plain


def test_markdown_summary_snapshot(snapshot):
    document, _ = _prepared()
    assert output.render_markdown(document) == snapshot


def test_table_lists_collectors_and_findings():
    document, _ = _prepared()
    buffer = io.StringIO()
    console = rich_console.Console(file=buffer, width=200, color_system=None)
    output.render_table(console, document)
    text = buffer.getvalue()
    assert "assured-workloads" in text
    assert "aw.violation.unresolved" in text
    assert "high, " in text


def test_write_bundle_is_private(tmp_path):
    _, text = _prepared()
    target = tmp_path / "evidence" / "run"
    written, warnings = output.write_bundle(target, STAMP, text, "# md\n")
    assert warnings == []
    assert conftest.mode(target) == 0o700
    assert [p.name for p in written] == [
        f"stellar-audit-{STAMP}.json",
        f"stellar-audit-{STAMP}.md",
        f"stellar-audit-{STAMP}.sha256",
    ]
    for path in written:
        assert conftest.mode(path) == 0o600
    sums = written[2].read_text().splitlines()
    digest = hashlib.sha256(written[0].read_bytes()).hexdigest()
    assert sums[0] == f"{digest}  {written[0].name}"


def test_write_bundle_refuses_overwrite_and_cleans_up(tmp_path):
    output.write_bundle(tmp_path, STAMP, "{}\n", "# md\n")
    (tmp_path / f"stellar-audit-{STAMP}.json").unlink()
    with pytest.raises(output.OutputError, match="overwrite"):
        output.write_bundle(tmp_path, STAMP, "{}\n", "# md\n")
    # The JSON written before the refusal is removed again.
    assert not (tmp_path / f"stellar-audit-{STAMP}.json").exists()


def test_write_bundle_refuses_symlink_and_file(tmp_path):
    real = tmp_path / "real"
    real.mkdir(mode=0o700)
    link = tmp_path / "link"
    link.symlink_to(real)
    with pytest.raises(output.OutputError, match="symlink"):
        output.write_bundle(link, STAMP, "{}\n", "# md\n")
    plain = tmp_path / "file"
    plain.write_text("x")
    with pytest.raises(output.OutputError, match="not a directory"):
        output.write_bundle(plain, STAMP, "{}\n", "# md\n")


def test_write_bundle_warns_on_shared_directory(tmp_path):
    shared = tmp_path / "shared"
    shared.mkdir()
    shared.chmod(0o755)
    _, warnings = output.write_bundle(shared, STAMP, "{}\n", "# md\n")
    assert "mode 755" in warnings[0]


def test_write_bundle_restores_umask(tmp_path):
    previous = os.umask(0o022)
    try:
        output.write_bundle(tmp_path / "out", STAMP, "{}\n", "# md\n")
        assert os.umask(0o022) == 0o022
    finally:
        os.umask(previous)


def test_render_markdown_escapes_resource_and_includes_warning_notes():
    report = model.Report(
        generated_at="2026-12-01T00:00:00Z",
        scope=model.Scope(
            org_id=audit_fakes.ORG_ID,
            roots=(audit_fakes.ORG,),
            projects=(),
            collectors=("vpc-sc",),
            aw_locations=("us",),
            constraints=(),
            build_locations=("global",),
            log_days=0,
        ),
        results=[
            model.CollectorResult(
                name="vpc-sc",
                findings=[
                    model.Finding(
                        rule="vpc_sc.test",
                        severity=model.Severity.LOW,
                        resource="projects/a|b\nc",
                        message="msg|pipe\nline",
                    )
                ],
                warnings=["Warning: API disabled on quota project"],
                notes=["Checked all perimeters."],
            )
        ],
    )
    document, _ = output.prepare(
        report.to_dict(), redact.Redactor(emails=False, key=KEY)
    )
    assert document["collectors"]["vpc-sc"]["status"] == "warning"
    markdown = output.render_markdown(document)
    assert "| low | `vpc_sc.test` | `projects/a\\|b c` | msg\\|pipe line |" in (
        markdown
    )
    assert "## Warnings" in markdown
    assert "- vpc-sc: Warning: API disabled on quota project" in markdown
    assert "## Notes" in markdown
    assert "- vpc-sc: Checked all perimeters." in markdown
    buffer = io.StringIO()
    console = rich_console.Console(file=buffer, width=200, color_system=None)
    output.render_table(console, document)
    assert "warning" in buffer.getvalue()


def test_render_table_escapes_rich_markup_in_cloud_strings():
    report = model.Report(
        generated_at="2026-12-01T00:00:00Z",
        scope=model.Scope(
            org_id=audit_fakes.ORG_ID,
            roots=(audit_fakes.ORG,),
            projects=(),
            collectors=("iam-deny",),
            aw_locations=("us",),
            constraints=(),
            build_locations=("global",),
            log_days=7,
        ),
        results=[
            model.CollectorResult(
                name="iam-deny",
                findings=[
                    model.Finding(
                        rule="iam_deny.actor.not_excepted",
                        severity=model.Severity.MEDIUM,
                        resource="policies/[/red]p1",
                        message="CEL expression resource.tags[/red] failed",
                    )
                ],
                errors=["entries.list [/red]view: bad [/bold]"],
                warnings=["Warning: truncated [/red] log"],
                notes=["Verify condition resource.matchTag([/red])"],
            )
        ],
    )
    document, _ = output.prepare(
        report.to_dict(), redact.Redactor(emails=False, key=KEY)
    )
    buffer = io.StringIO()
    console = rich_console.Console(file=buffer, width=240, color_system=None)
    output.render_table(console, document)
    rendered = buffer.getvalue()
    assert "[/red]" in rendered
    assert "resource.tags[/red]" in rendered
    assert "resource.matchTag([/red])" in rendered
