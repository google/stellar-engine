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

"""Cloud Build triggers, workload identity providers, fleet memberships.

This is the readiness inventory to review before custom constraints on
Cloud Build, Workload Identity Federation, or fleet registration are
enforced. A project is read only for the services it has enabled, so a
disabled API is skipped rather than reported as an error.
"""

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import context
from stellar_engine.audit import model
from stellar_engine.gcp import api

NAME = "inventory"
RULE_NO_CONDITION = "wif.provider.no_attribute_condition"
RULE_DEFAULT_SA = "cloudbuild.trigger.default_service_account"
CLOUDBUILD = "cloudbuild.googleapis.com"
IAM = "iam.googleapis.com"
GKEHUB = "gkehub.googleapis.com"
# GKE creates `<project>.svc.id.goog` pools itself; they have no providers.
_GKE_POOL_SUFFIX = ".svc.id.goog"
_WIF_DOC = (
    "https://cloud.google.com/iam/docs/workload-identity-federation#conditions"
)


def _trigger_repo(doc: audit_api.Json) -> str:
    event_cfg = doc.get("repositoryEventConfig") or {}
    if event_cfg.get("repository"):
        return str(event_cfg["repository"])
    github = doc.get("github") or {}
    if github.get("owner") or github.get("name"):
        return "/".join(
            part for part in (github.get("owner"), github.get("name")) if part
        )
    template = doc.get("triggerTemplate") or {}
    if template.get("repoName"):
        parts = [template.get("projectId"), template.get("repoName")]
        return "/".join(str(part) for part in parts if part)
    source_to_build = doc.get("sourceToBuild") or {}
    if source_to_build.get("repository") or source_to_build.get("uri"):
        return str(
            source_to_build.get("repository") or source_to_build.get("uri")
        )
    bitbucket = doc.get("bitbucketServerTriggerConfig") or {}
    if bitbucket.get("projectKey") or bitbucket.get("repoSlug"):
        return "/".join(
            part
            for part in (
                bitbucket.get("projectKey"),
                bitbucket.get("repoSlug"),
            )
            if part
        )
    return ""


def _trigger(doc: audit_api.Json, location: str) -> dict:
    git_file = doc.get("gitFileSource") or {}
    return {
        "name": doc.get("name", ""),
        "id": doc.get("id", ""),
        "location": location,
        "disabled": bool(doc.get("disabled")),
        "service_account": doc.get("serviceAccount", ""),
        "filename": doc.get("filename") or git_file.get("path", ""),
        "repository": _trigger_repo(doc),
        "approval_required": bool(
            (doc.get("approvalConfig") or {}).get("approvalRequired")
        ),
    }


def _provider(doc: audit_api.Json) -> dict:
    kind = next(
        (key for key in ("oidc", "aws", "saml", "x509") if key in doc), ""
    )
    return {
        "name": doc.get("name", ""),
        "state": doc.get("state", ""),
        "disabled": bool(doc.get("disabled")),
        "kind": kind,
        "issuer_uri": (doc.get("oidc") or {}).get("issuerUri", ""),
        "aws_account_id": (doc.get("aws") or {}).get("accountId", ""),
        "attribute_condition": doc.get("attributeCondition", ""),
        "attribute_mapping": sorted((doc.get("attributeMapping") or {}).keys()),
    }


def _read_builds(
    ctx: context.Context, project: context.Project, partial: context.Partial
) -> list[dict]:
    triggers = []
    for location in ctx.options.build_locations:
        try:
            listed = ctx.api.list_build_triggers(project.project_id, location)
        except api.CloudError as error:
            partial.error(
                "triggers.list", f"{project.name}/locations/{location}", error
            )
            continue
        for doc in listed:
            trigger = _trigger(doc, location)
            triggers.append(trigger)
            if not trigger["service_account"] and not trigger["disabled"]:
                partial.findings.append(
                    model.Finding(
                        rule=RULE_DEFAULT_SA,
                        severity=model.Severity.LOW,
                        resource=(
                            f"{project.name}/locations/{location}/triggers/"
                            f"{trigger['id'] or trigger['name']}"
                        ),
                        message=(
                            "The trigger sets no service account, so builds "
                            "run as the project default build identity."
                        ),
                        remediation=(
                            "Set a dedicated least-privilege service account "
                            "on the trigger."
                        ),
                    )
                )
    return triggers


def _read_wif(
    ctx: context.Context, project: context.Project, partial: context.Partial
) -> list[dict]:
    try:
        pools = ctx.api.list_wif_pools(project.project_id)
    except api.CloudError as error:
        partial.error("workloadIdentityPools.list", project.name, error)
        return []
    summaries = []
    for pool in pools:
        name = str(pool.get("name", ""))
        if name.endswith(_GKE_POOL_SUFFIX) or pool.get("state") == "DELETED":
            continue
        entry: dict = {
            "name": name,
            "state": pool.get("state", ""),
            "disabled": bool(pool.get("disabled")),
        }
        try:
            providers = [_provider(p) for p in ctx.api.list_wif_providers(name)]
        except api.CloudError as error:
            partial.error("providers.list", name, error)
            providers = []
        entry["providers"] = providers
        summaries.append(entry)
        for provider in providers:
            active = provider["state"] in ("", "ACTIVE")
            if (
                active
                and not provider["disabled"]
                and not provider["attribute_condition"]
            ):
                partial.findings.append(
                    model.Finding(
                        rule=RULE_NO_CONDITION,
                        severity=model.Severity.MEDIUM,
                        resource=provider["name"],
                        message=(
                            "The provider has no attribute condition, so "
                            "every identity that the issuer signs tokens for "
                            "can get a federated token."
                        ),
                        remediation=(
                            "Add an attribute condition that pins the "
                            f"repository, account, or subject; see {_WIF_DOC}."
                        ),
                    )
                )
    return summaries


def _read_fleet(
    ctx: context.Context, project: context.Project, partial: context.Partial
) -> list[dict]:
    try:
        memberships = ctx.api.list_memberships(project.project_id)
    except api.CloudError as error:
        partial.error("memberships.list", project.name, error)
        return []
    return [
        {
            "name": m.get("name", ""),
            "state": (m.get("state") or {}).get("code", ""),
            "cluster": ((m.get("endpoint") or {}).get("gkeCluster") or {}).get(
                "resourceLink", ""
            ),
            "issuer": (m.get("authority") or {}).get("issuer", ""),
        }
        for m in memberships
    ]


def _read_project(
    ctx: context.Context, project: context.Project
) -> context.Partial:
    partial = context.Partial()
    services = ctx.services.get(project.project_id)
    entry: dict = {"project_id": project.project_id}
    if services is None:
        partial.notes.append(
            f"{project.name}: enabled services unknown, inventory skipped."
        )
        partial.data = entry
        return partial
    enabled = set(services)
    if CLOUDBUILD in enabled:
        entry["build_triggers"] = _read_builds(ctx, project, partial)
    if IAM in enabled:
        entry["wif_pools"] = _read_wif(ctx, project, partial)
    if GKEHUB in enabled:
        entry["fleet_memberships"] = _read_fleet(ctx, project, partial)
    partial.data = entry
    return partial


def collect(ctx: context.Context) -> model.CollectorResult:
    """Reads the readiness inventory of every walked and named project."""
    result = model.CollectorResult(NAME)
    reads = context.fan_out(
        ctx.projects,
        lambda project: _read_project(ctx, project),
        ctx.options.workers,
    )
    entries = []
    for read in reads:
        read.merge_into(result)
        entry = read.data
        if len(entry) > 1:
            entries.append(entry)
    result.data = {"projects": entries}
    if any(
        CLOUDBUILD in (ctx.services.get(project.project_id) or ())
        for project in ctx.projects
    ):
        result.notes.append(
            "Queried Cloud Build trigger locations: "
            f"{', '.join(ctx.options.build_locations)}; pass "
            "--build-location to check other regions."
        )
    return result
