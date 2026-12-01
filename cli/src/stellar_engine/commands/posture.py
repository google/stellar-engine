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

"""The `stellar audit` command, a read-only Day-2 posture collector.

Exit codes: 0 when every read succeeded and nothing was found, 1 when every
read succeeded and there are findings, and 2 when any read failed, the input
is invalid, or `--strict` meets a partial-coverage warning. A failed read wins
over findings, because an incomplete audit can hide a finding.
"""

from collections.abc import Mapping
import enum
import json
import os
import pathlib
import re
import shutil
import subprocess
from typing import Annotated, Any

import typer

from stellar_engine import paths
from stellar_engine import repo as repo_lib
from stellar_engine.audit import context
from stellar_engine.audit import live as audit_live
from stellar_engine.audit import model
from stellar_engine.audit import output
from stellar_engine.audit import redact
from stellar_engine.audit import runner
from stellar_engine.commands import common
from stellar_engine.config import answers as answers_lib
from stellar_engine.config import derive
from stellar_engine.config import models
from stellar_engine.gcp import api
from stellar_engine.gcp import live

_NUMERIC = re.compile(r"^[0-9]{1,20}$")
_PROJECT = re.compile(r"^[a-z][a-z0-9-]{4,28}[a-z0-9]$")
_LOCATION = re.compile(r"^[a-z0-9-]{1,40}$")
_CONSTRAINT = re.compile(r"^(?:constraints/)?[A-Za-z][A-Za-z0-9_.]{2,200}$")
_SERVICE = re.compile(r"^[a-z0-9.-]{3,200}$")
_GCLOUD_TIMEOUT_SECONDS = 5


class Format(enum.StrEnum):
    """Output formats of `stellar audit`."""

    TABLE = "table"
    JSON = "json"


def _validated(
    values: list[str] | None, pattern: re.Pattern[str], flag: str
) -> tuple[str, ...]:
    """Returns the values when each matches `pattern`, or exits 2."""
    for value in values or []:
        if not pattern.fullmatch(value):
            common.fail(f"Invalid {flag} value {value!r}.")
    return tuple(dict.fromkeys(values or []))


def _read_gcloud_config() -> dict[str, Any]:
    if shutil.which("gcloud") is None:
        return {}
    try:
        completed = subprocess.run(
            ["gcloud", "config", "list", "--format=json"],
            capture_output=True,
            check=True,
            shell=False,
            text=True,
            timeout=_GCLOUD_TIMEOUT_SECONDS,
        )
        data = json.loads(completed.stdout)
    except OSError, subprocess.SubprocessError, ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def _gcloud_quota_project(
    environ: Mapping[str, str] | None = None,
) -> str | None:
    env = os.environ if environ is None else environ
    for var in (
        "GOOGLE_CLOUD_QUOTA_PROJECT",
        "CLOUDSDK_BILLING_QUOTA_PROJECT",
        "CLOUDSDK_CORE_PROJECT",
    ):
        value = env.get(var, "").strip()
        if value and _PROJECT.fullmatch(value):
            return value
    config = _read_gcloud_config()
    for section_name, key in (
        ("billing", "quota_project"),
        ("core", "project"),
    ):
        section = config.get(section_name)
        if isinstance(section, Mapping):
            value = str(section.get(key) or "").strip()
            if value and _PROJECT.fullmatch(value):
                return value
    return None


def _resolve_home(
    home_flag: pathlib.Path | None,
    repo_flag: pathlib.Path | None,
    *,
    require: bool,
) -> paths.Home | None:
    if home_flag is not None or os.environ.get(paths.HOME_ENV_VAR, "").strip():
        resolved = paths.resolve_home(home_flag, os.environ, pathlib.Path.cwd())
        return paths.Home(resolved.path)
    try:
        root = repo_lib.find_root(repo_flag)
    except repo_lib.RepoError as error:
        if require:
            common.fail(str(error))
        return None
    resolved = paths.resolve_home(None, os.environ, root)
    return paths.Home(resolved.path)


def _load_audit_answers(
    env_name: str | None,
    home_flag: pathlib.Path | None,
    repo_flag: pathlib.Path | None,
    org_flag: str | None,
) -> models.Answers | None:
    home_obj = _resolve_home(home_flag, repo_flag, require=bool(env_name))
    if home_obj is None:
        return None
    selected = env_name or home_obj.current()
    if not selected:
        return None
    with common.ExitOn(ValueError):
        env_paths = home_obj.env(selected)
    if not env_paths.answers.is_file():
        if env_name:
            common.fail(
                f"No answers for {selected} at {env_paths.answers}. Run "
                f"`stellar init --prefix {selected}` first."
            )
        return None
    with common.ExitOn(answers_lib.AnswersError):
        answers = answers_lib.load(env_paths.answers)
    if org_flag and answers.organization.id != org_flag:
        if env_name:
            common.fail(
                f"--org {org_flag} does not match organization "
                f"{answers.organization.id} in {env_paths.answers}."
            )
        return None
    typer.echo(f"Reading answers from {env_paths.answers}.", err=True)
    return answers


def _resolve_quota_project(
    quota_project: str | None, answers: models.Answers | None
) -> str | None:
    if quota_project and not _PROJECT.fullmatch(quota_project):
        common.fail(f"Invalid --quota-project value {quota_project!r}.")
    resolved = quota_project or _gcloud_quota_project(os.environ)
    if (
        not resolved
        and answers is not None
        and answers.billing_override is not None
        and _PROJECT.fullmatch(answers.billing_override.billing_project)
    ):
        resolved = answers.billing_override.billing_project
    return resolved


def _validate_collectors(collector: list[str] | None) -> tuple[str, ...]:
    selected = _validated(collector, re.compile(r"^[a-z-]+$"), "--collector")
    unknown = [name for name in selected if name not in runner.COLLECTORS]
    if unknown:
        common.fail(
            f"Unknown --collector {', '.join(unknown)}; choose from "
            f"{', '.join(runner.COLLECTORS)}."
        )
    return selected


def audit(
    org: Annotated[
        str | None,
        typer.Option(envvar="STELLAR_ORG_ID", help="Organization ID."),
    ] = None,
    env_name: Annotated[
        str | None,
        typer.Option(
            "--env",
            "--prefix",
            envvar="STELLAR_PREFIX",
            help=(
                "Environment prefix whose answers fill unset --org, "
                "--aw-location, and --build-location. Defaults to the current "
                "environment."
            ),
        ),
    ] = None,
    folder: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Folder ID to walk instead of the whole organization. "
                "Repeatable."
            ),
        ),
    ] = None,
    project: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Project ID to inventory even outside the walk, such as an "
                "automation or platform project; deny policies, log "
                "buckets, and --log-days queries also read it. Repeatable."
            ),
        ),
    ] = None,
    collector: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Collector to run: "
                f"{', '.join(runner.COLLECTORS)}. Repeatable; defaults to all."
            ),
        ),
    ] = None,
    aw_location: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Assured Workloads location that holds workloads, such as us "
                "or us-east4. Repeatable; defaults to the environment "
                "compliance location, or us and us-east4."
            ),
        ),
    ] = None,
    constraint: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Organization policy constraint to read on every folder and "
                "project. Repeatable; defaults to "
                f"{', '.join(context.DEFAULT_CONSTRAINTS)}."
            ),
        ),
    ] = None,
    build_location: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Cloud Build location to list triggers in. Repeatable; "
                "defaults to the environment region and global, or global "
                "and us-east4."
            ),
        ),
    ] = None,
    ignore_service: Annotated[
        list[str] | None,
        typer.Option(
            help=(
                "Service that never counts as disallowed, for a service that "
                "gcp.restrictServiceUsage does not govern. Repeatable."
            ),
        ),
    ] = None,
    max_depth: Annotated[
        int,
        typer.Option(min=0, max=20, help="Deepest folder level to walk."),
    ] = 6,
    violation_limit: Annotated[
        int,
        typer.Option(
            min=1, max=10000, help="Most violations to read per workload."
        ),
    ] = 1000,
    log_days: Annotated[
        int,
        typer.Option(
            min=0,
            max=30,
            help=(
                "Days of Admin Activity and VPC Service Controls audit logs "
                "to read in the --project projects. 0 reads no logs."
            ),
        ),
    ] = 0,
    log_limit: Annotated[
        int,
        typer.Option(min=1, max=10000, help="Most log entries per query."),
    ] = 500,
    workers: Annotated[
        int,
        typer.Option(min=1, max=32, help="Parallel per-project reads."),
    ] = 8,
    output_format: Annotated[
        Format,
        typer.Option("--format", help="Print a table or JSON."),
    ] = Format.TABLE,
    output_dir: Annotated[
        pathlib.Path | None,
        typer.Option(
            "--output",
            help=(
                "Also write the JSON report, a Markdown summary, and their "
                "SHA-256 sums to this directory, created with mode 700."
            ),
            file_okay=False,
        ),
    ] = None,
    redact_emails: Annotated[
        bool | None,
        typer.Option(
            "--redact/--no-redact",
            help=(
                "Hash user email addresses. Defaults to on with --output and "
                "off otherwise. Credentials are always redacted."
            ),
        ),
    ] = None,
    quota_project: Annotated[
        str | None,
        typer.Option(
            envvar="STELLAR_QUOTA_PROJECT",
            help=(
                "Project billed for API quota, which user credentials need "
                "for Assured Workloads and Access Context Manager. Defaults to "
                "gcloud billing/quota_project or core/project."
            ),
        ),
    ] = None,
    strict: Annotated[
        bool,
        typer.Option(
            "--strict",
            help="Exit 2 on partial-coverage warnings as well as errors.",
        ),
    ] = False,
    transport: Annotated[
        str | None,
        typer.Option(
            "--transport",
            help=(
                "Google Cloud API transport: grpc or rest. Defaults to "
                f"${live.TRANSPORT_ENV_VAR}, then grpc."
            ),
        ),
    ] = None,
    home: common.HomeOption = None,
    repo: common.RepoOption = None,
):
    """Collect read-only Day-2 posture evidence from Google Cloud.

    The audit lists Assured Workloads violations and pending updates,
    effective organization policies with enabled services that
    gcp.restrictServiceUsage does not allow, IAM Deny policies and log
    buckets, VPC Service Controls perimeters and dry-run drift, and the
    Cloud Build, Workload Identity Federation, and fleet inventory. It only
    calls list and get methods and never changes a resource.
    """
    if org and not _NUMERIC.fullmatch(org):
        common.fail(f"Invalid --org value {org!r}.")
    answers = _load_audit_answers(env_name, home, repo, org)
    resolved_org = org or (answers.organization.id if answers else None)
    if not resolved_org:
        common.fail("Pass --org, --env, or set STELLAR_ORG_ID.")
    selected = _validate_collectors(collector)
    if output_dir is not None and output_dir.is_symlink():
        common.fail(f"Refusing to write into symlink {output_dir}.")
    resolved_quota = _resolve_quota_project(quota_project, answers)
    default_aw = (
        (derive.compliance_location(answers),)
        if answers is not None
        else context.DEFAULT_AW_LOCATIONS
    )
    default_build = (
        tuple(dict.fromkeys((answers.region, "global")))
        if answers is not None
        else context.DEFAULT_BUILD_LOCATIONS
    )
    options = context.Options(
        org_id=resolved_org,
        folders=_validated(folder, _NUMERIC, "--folder"),
        projects=_validated(project, _PROJECT, "--project"),
        aw_locations=_validated(aw_location, _LOCATION, "--aw-location")
        or default_aw,
        constraints=tuple(
            dict.fromkeys(
                c.removeprefix("constraints/")
                for c in _validated(constraint, _CONSTRAINT, "--constraint")
            )
        )
        or context.DEFAULT_CONSTRAINTS,
        build_locations=_validated(
            build_location, _LOCATION, "--build-location"
        )
        or default_build,
        max_depth=max_depth,
        violation_limit=violation_limit,
        log_days=log_days,
        log_limit=log_limit,
        ignore_services=_validated(
            ignore_service, _SERVICE, "--ignore-service"
        ),
        workers=workers,
    )
    with common.ExitOn(ValueError):
        cloud = audit_live.LiveAuditApi(
            transport=transport, quota_project=resolved_quota
        )
    with common.ExitOn(api.CredentialsError, code=model.EXIT_ERRORS):
        _ = cloud.credentials
    err_console = common.console(stderr=True)
    with common.ExitOn(api.CredentialsError, code=model.EXIT_ERRORS):
        if output_format is Format.JSON:
            report = runner.run(cloud, options, list(selected))
        else:
            with err_console.status("Collecting audit evidence..."):
                report = runner.run(cloud, options, list(selected))
    redactor = redact.Redactor(
        emails=redact_emails
        if redact_emails is not None
        else output_dir is not None
    )
    with common.ExitOn(redact.RedactionError, code=model.EXIT_ERRORS):
        document, text = output.prepare(report.to_dict(strict=strict), redactor)
    if output_format is Format.JSON:
        typer.echo(text, nl=False)
    else:
        output.render_table(common.console(), document)
    if output_dir is not None:
        stamp = report.generated_at.replace("-", "").replace(":", "")
        with common.ExitOn(output.OutputError, code=model.EXIT_ERRORS):
            written, warnings = output.write_bundle(
                output_dir, stamp, text, output.render_markdown(document)
            )
        for warning in warnings:
            common.warn(warning)
        for path in written:
            typer.echo(f"Wrote {path}", err=True)
    raise typer.Exit(report.exit_code(strict=strict))
