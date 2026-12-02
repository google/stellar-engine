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

"""Tests for the `stellar audit` command."""

import json

import pytest

import audit_fakes
import conftest
from stellar_engine import cli
from stellar_engine import paths
from stellar_engine.audit import live as audit_live
from stellar_engine.commands import audit as audit_cmd
from stellar_engine.gcp import api
from stellar_engine.gcp import live

pytestmark = pytest.mark.usefixtures("isolated_home", "isolated_gcloud")

BASE = ["audit", "--org", audit_fakes.ORG_ID, "--workers", "1"]


@pytest.fixture
def isolated_gcloud(monkeypatch):
    """Keeps local gcloud properties and quota env vars out of tests."""
    for var in (
        "STELLAR_QUOTA_PROJECT",
        "GOOGLE_CLOUD_QUOTA_PROJECT",
        "CLOUDSDK_BILLING_QUOTA_PROJECT",
        "CLOUDSDK_CORE_PROJECT",
    ):
        monkeypatch.delenv(var, raising=False)
    monkeypatch.setattr(audit_cmd, "_read_gcloud_config", lambda: {})


@pytest.fixture
def fake_audit(monkeypatch):
    """Makes `stellar audit` use an `audit_fakes.FakeAuditApi`."""
    fake = audit_fakes.FakeAuditApi()
    built = {}

    def factory(transport=None, quota_project=None, **_kwargs):
        built["transport"] = live.resolve_transport(transport)
        built["quota_project"] = quota_project
        return fake

    monkeypatch.setattr(audit_live, "LiveAuditApi", factory)
    monkeypatch.delenv(live.TRANSPORT_ENV_VAR, raising=False)
    monkeypatch.delenv("STELLAR_ORG_ID", raising=False)
    fake.built = built  # type: ignore[attr-defined]
    return fake


def test_clean_run_exits_zero(cli_runner, fake_audit):
    fake_audit.clean()
    outcome = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert outcome.exit_code == 0, outcome.output
    document = json.loads(outcome.stdout)
    assert document["exit_code"] == 0
    assert document["findings"] == []


def test_findings_exit_one_with_table(cli_runner, fake_audit, monkeypatch):
    monkeypatch.setenv("COLUMNS", "250")
    outcome = cli_runner.invoke(cli.app, BASE)
    assert outcome.exit_code == 1, outcome.output
    assert "aw.violation.unresolved" in outcome.stdout
    assert "Collector" in outcome.stdout


def test_read_errors_exit_two(cli_runner, fake_audit):
    fake_audit.clean()
    fake_audit.errors["list_workloads"] = api.AccessDeniedError("denied")
    outcome = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert outcome.exit_code == 2
    document = json.loads(outcome.stdout)
    assert document["collectors"]["assured-workloads"]["status"] == "error"
    assert document["summary"]["errors"] == 2


def test_collector_selection(cli_runner, fake_audit):
    outcome = cli_runner.invoke(
        cli.app, [*BASE, "--format", "json", "--collector", "vpc-sc"]
    )
    document = json.loads(outcome.stdout)
    assert list(document["collectors"]) == ["hierarchy", "vpc-sc"]
    assert document["scope"]["collectors"] == ["vpc-sc"]


@pytest.mark.parametrize(
    "args",
    [
        ["--org", "abc"],
        ["--folder", "1/2"],
        ["--project", "Bad_Project"],
        ["--aw-location", "us/x"],
        ["--collector", "nope"],
        ["--quota-project", "x"],
        ["--log-days", "31"],
    ],
)
def test_invalid_input_exits_two(cli_runner, fake_audit, args):
    outcome = cli_runner.invoke(cli.app, [*BASE, *args])
    assert outcome.exit_code == 2
    assert fake_audit.calls == []


def test_missing_org_exits_two(cli_runner, fake_audit):
    outcome = cli_runner.invoke(cli.app, ["audit"])
    assert outcome.exit_code == 2
    assert "STELLAR_ORG_ID" in outcome.output


def test_org_from_environment(cli_runner, fake_audit, monkeypatch):
    monkeypatch.setenv("STELLAR_ORG_ID", audit_fakes.ORG_ID)
    outcome = cli_runner.invoke(
        cli.app, ["audit", "--format", "json", "--collector", "vpc-sc"]
    )
    assert json.loads(outcome.stdout)["scope"]["org_id"] == audit_fakes.ORG_ID


def test_transport_and_quota_project_are_passed(cli_runner, fake_audit):
    cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--collector",
            "vpc-sc",
            "--transport",
            "rest",
            "--quota-project",
            "billing-prj",
        ],
    )
    assert fake_audit.built == {
        "transport": "rest",
        "quota_project": "billing-prj",
    }


def test_invalid_transport_exits_two(cli_runner, fake_audit):
    outcome = cli_runner.invoke(cli.app, [*BASE, "--transport", "http"])
    assert outcome.exit_code == 2
    assert "Invalid transport" in outcome.output


def test_missing_credentials_exit_two(cli_runner, monkeypatch):
    class _NoCredentials:
        @property
        def credentials(self):
            raise api.CredentialsError(
                "run gcloud auth application-default login"
            )

    monkeypatch.setattr(
        audit_live, "LiveAuditApi", lambda **_kwargs: _NoCredentials()
    )
    outcome = cli_runner.invoke(cli.app, BASE)
    assert outcome.exit_code == 2
    assert "application-default login" in outcome.output


def test_output_writes_private_redacted_files(cli_runner, fake_audit, tmp_path):
    target = tmp_path / "audit"
    outcome = cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--format",
            "json",
            "--output",
            str(target),
            "--project",
            audit_fakes.PLATFORM_PROJECT,
            "--log-days",
            "7",
        ],
    )
    assert outcome.exit_code == 1, outcome.output
    files = sorted(target.iterdir())
    assert [p.suffix for p in files] == [".json", ".md", ".sha256"]
    assert conftest.mode(target) == 0o700
    for path in files:
        assert conftest.mode(path) == 0o600
    written = files[0].read_text()
    assert "bob@example.com" not in written
    assert "bob@example.com" not in outcome.stdout
    assert written == outcome.stdout
    assert "Wrote " in outcome.stderr


def test_no_redact_keeps_emails_in_files(cli_runner, fake_audit, tmp_path):
    outcome = cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--format",
            "json",
            "--output",
            str(tmp_path / "out"),
            "--no-redact",
            "--project",
            audit_fakes.PLATFORM_PROJECT,
            "--log-days",
            "7",
        ],
    )
    assert "bob@example.com" in outcome.stdout


def test_stdout_keeps_emails_by_default(cli_runner, fake_audit):
    outcome = cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--format",
            "json",
            "--project",
            audit_fakes.PLATFORM_PROJECT,
            "--log-days",
            "7",
        ],
    )
    assert "bob@example.com" in outcome.stdout
    redacted = cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--format",
            "json",
            "--redact",
            "--project",
            audit_fakes.PLATFORM_PROJECT,
            "--log-days",
            "7",
        ],
    )
    assert "bob@example.com" not in redacted.stdout


def test_credentials_in_cloud_data_never_print(cli_runner, fake_audit):
    secret = "ya29" + ".leaked-token-value"
    fake_audit.state["workloads"]["us"][0]["displayName"] = secret
    outcome = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert secret not in outcome.stdout
    assert "[REDACTED]" in outcome.stdout


def test_output_refuses_symlink_directory(cli_runner, fake_audit, tmp_path):
    real = tmp_path / "real"
    real.mkdir()
    link = tmp_path / "link"
    link.symlink_to(real, target_is_directory=True)
    outcome = cli_runner.invoke(
        cli.app, [*BASE, "--collector", "vpc-sc", "--output", str(link)]
    )
    assert outcome.exit_code == 2
    assert "symlink" in outcome.output
    assert list(real.iterdir()) == []


def test_audit_is_registered_in_help(cli_runner):
    outcome = cli_runner.invoke(cli.app, ["--help"])
    assert "audit" in outcome.stdout


def _write_answers(home, prefix="abc", org_id=audit_fakes.ORG_ID, **extra):
    env_paths = paths.Home(home).env(prefix)
    env_paths.root.mkdir(parents=True, exist_ok=True)
    lines = [
        "schema_version: 1",
        f"prefix: {prefix}",
        "organization:",
        f"  id: '{org_id}'",
        "  domain: example.com",
        "  customer_id: C01234567",
        "billing:",
        "  account_id: 000000-AAAAAA-BBBBBB",
        "bootstrap_project: abc-bootstrap",
        f"region: {extra.get('region', 'us-west1')}",
        "compliance:",
        "  regime: IL5",
    ]
    if extra.get("location"):
        lines.append(f"  location: {extra['location']}")
    lines.append("alert_email: alerts@example.com")
    env_paths.answers.write_text("\n".join(lines) + "\n", encoding="utf-8")


def test_audit_uses_env_answers_and_gcloud_quota_project(
    cli_runner, fake_audit, isolated_home, monkeypatch
):
    fake_audit.clean()
    _write_answers(isolated_home, prefix="abc", region="us-west1")
    monkeypatch.setattr(
        audit_cmd,
        "_read_gcloud_config",
        lambda: {"billing": {"quota_project": "quota-prj-1"}},
    )
    outcome = cli_runner.invoke(
        cli.app, ["audit", "--env", "abc", "--format", "json", "--workers", "1"]
    )
    assert outcome.exit_code == 0, outcome.output
    document = json.loads(outcome.stdout)
    assert document["scope"]["org_id"] == audit_fakes.ORG_ID
    assert document["scope"]["aw_locations"] == ["us-west1"]
    assert document["scope"]["build_locations"] == ["us-west1", "global"]
    assert fake_audit.built["quota_project"] == "quota-prj-1"


def test_audit_auto_discovers_current_env_unless_org_differs(
    cli_runner, fake_audit, isolated_home, monkeypatch
):
    fake_audit.clean()
    _write_answers(
        isolated_home, prefix="abc", region="us-west1", location="us"
    )
    paths.Home(isolated_home).set_current("abc")
    monkeypatch.setattr(
        audit_cmd,
        "_read_gcloud_config",
        lambda: {"core": {"project": "core-prj-1"}},
    )
    matched = cli_runner.invoke(cli.app, ["audit", "--format", "json"])
    assert matched.exit_code == 0, matched.output
    scope = json.loads(matched.stdout)["scope"]
    assert scope["aw_locations"] == ["us"]
    assert scope["build_locations"] == ["us-west1", "global"]
    assert fake_audit.built["quota_project"] == "core-prj-1"

    other = cli_runner.invoke(
        cli.app,
        [
            "audit",
            "--org",
            "999999999999",
            "--collector",
            "vpc-sc",
            "--format",
            "json",
        ],
    )
    assert other.exit_code == 0, other.output
    other_scope = json.loads(other.stdout)["scope"]
    assert other_scope["aw_locations"] == ["us", "us-east4"]
    assert other_scope["build_locations"] == ["global", "us-east4"]


def test_audit_mismatched_env_and_org_exits_two(
    cli_runner, fake_audit, isolated_home
):
    _write_answers(isolated_home, prefix="abc", org_id="111111111111")
    outcome = cli_runner.invoke(
        cli.app, ["audit", "--env", "abc", "--org", audit_fakes.ORG_ID]
    )
    assert outcome.exit_code == 2
    assert "does not match" in outcome.output


def test_audit_optional_api_disabled_warns_unless_strict(
    cli_runner, fake_audit
):
    fake_audit.clean()
    fake_audit.errors["list_workloads"] = api.ApiDisabledError(
        "assuredworkloads.googleapis.com", "quota-prj"
    )
    fake_audit.errors["list_access_policies"] = api.ApiDisabledError(
        "accesscontextmanager.googleapis.com", "quota-prj"
    )
    relaxed = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert relaxed.exit_code == 0, relaxed.output
    document = json.loads(relaxed.stdout)
    assert document["collectors"]["assured-workloads"]["status"] == "warning"
    assert document["collectors"]["vpc-sc"]["status"] == "warning"
    strict = cli_runner.invoke(cli.app, [*BASE, "--strict", "--format", "json"])
    assert strict.exit_code == 2, strict.output


def test_audit_without_env_records_default_location_notes(
    cli_runner, fake_audit
):
    outcome = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert outcome.exit_code == 1, outcome.output
    document = json.loads(outcome.stdout)
    assert any(
        "us, us-east4" in note
        for note in document["collectors"]["assured-workloads"]["notes"]
    )
    assert any(
        "global, us-east4" in note
        for note in document["collectors"]["inventory"]["notes"]
    )


def test_refresh_error_during_run_exits_two(cli_runner, fake_audit):
    fake_audit.errors["list_workloads"] = api.CredentialsError(
        "Reauthentication is needed."
    )
    outcome = cli_runner.invoke(cli.app, [*BASE, "--format", "json"])
    assert outcome.exit_code == 2
    assert "Reauthentication" in outcome.output


def test_constraint_accepts_and_normalizes_constraints_prefix(
    cli_runner, fake_audit
):
    fake_audit.clean()
    outcome = cli_runner.invoke(
        cli.app,
        [
            *BASE,
            "--collector",
            "org-policy",
            "--constraint",
            "constraints/gcp.restrictServiceUsage",
            "--format",
            "json",
        ],
    )
    assert outcome.exit_code == 0, outcome.output
    document = json.loads(outcome.stdout)
    assert document["scope"]["constraints"] == ["gcp.restrictServiceUsage"]


def test_empty_stellar_prefix_does_not_fail_on_mismatched_current(
    cli_runner, fake_audit, isolated_home, monkeypatch
):
    fake_audit.clean()
    _write_answers(isolated_home, prefix="abc", org_id="111111111111")
    paths.Home(isolated_home).set_current("abc")
    monkeypatch.setenv("STELLAR_PREFIX", "")
    outcome = cli_runner.invoke(
        cli.app, [*BASE, "--collector", "vpc-sc", "--format", "json"]
    )
    assert outcome.exit_code == 0, outcome.output
    document = json.loads(outcome.stdout)
    assert document["scope"]["org_id"] == audit_fakes.ORG_ID
