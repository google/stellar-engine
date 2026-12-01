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

"""Assured Workloads workloads, violations, and pending updates.

Each workload is listed in the locations that `--aw-location` names. The
API answers per location, so a workload created in `us` is invisible to a
listing in `us-east4`; a run that finds no workload says so in a note.
"""

import collections

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import context
from stellar_engine.audit import model
from stellar_engine.gcp import api

NAME = "assured-workloads"
RULE_VIOLATION = "aw.violation.unresolved"
RULE_VIOLATION_EXCEPTION = "aw.violation.exception"
RULE_UPDATE = "aw.update.available"
_OPS_DOC = "docs/assured-workloads-operations.md"


def _workload_summary(doc: audit_api.Json, location: str) -> dict:
    status = doc.get("complianceStatus") or {}
    return {
        "name": str(doc.get("name") or ""),
        "display_name": str(doc.get("displayName") or ""),
        "location": location,
        "compliance_regime": str(doc.get("complianceRegime") or ""),
        "partner": str(doc.get("partner") or ""),
        "resources": [
            {
                "resource_id": str(r.get("resourceId") or ""),
                "resource_type": str(r.get("resourceType") or ""),
            }
            for r in doc.get("resources") or []
        ],
        "resource_settings": [
            {
                "resource_type": str(s.get("resourceType") or ""),
                "display_name": str(s.get("displayName") or ""),
            }
            for s in doc.get("resourceSettings") or []
        ],
        "kms_settings": bool(doc.get("kmsSettings")),
        "resource_monitoring_enabled": bool(
            doc.get("resourceMonitoringEnabled")
        ),
        "violation_notifications_enabled": bool(
            doc.get("violationNotificationsEnabled")
        ),
        "compliant_but_disallowed_services": sorted(
            doc.get("compliantButDisallowedServices") or []
        ),
        "compliance_status": {
            key: int(value) for key, value in status.items() if value
        },
    }


def _violation_summary(doc: audit_api.Json) -> dict:
    return {
        "name": str(doc.get("name") or ""),
        "state": str(doc.get("state") or ""),
        "category": str(doc.get("category") or ""),
        "violation_type": str(doc.get("violationType") or ""),
        "constraint": str(doc.get("orgPolicyConstraint") or ""),
        "non_compliant_org_policy": str(doc.get("nonCompliantOrgPolicy") or ""),
        "resource_name": str(doc.get("resourceName") or ""),
        "resource_type": str(doc.get("resourceType") or ""),
        "parent_violation": str(
            doc.get("associatedOrgPolicyViolationId") or ""
        ),
        "acknowledged": bool(doc.get("acknowledged")),
        "begin_time": str(doc.get("beginTime") or ""),
    }


def _violation_findings(
    workload: str, violations: list[dict]
) -> list[model.Finding]:
    groups: dict[tuple[str, str, str], list[dict]] = collections.defaultdict(
        list
    )
    for violation in violations:
        state = violation["state"]
        if state not in ("UNRESOLVED", "EXCEPTION"):
            continue
        subject = (
            violation["non_compliant_org_policy"]
            or violation["constraint"]
            or violation["resource_type"]
            or "unknown"
        )
        groups[(state, violation["category"] or "unknown", subject)].append(
            violation
        )
    findings = []
    for (state, category, subject), group in sorted(groups.items()):
        if state == "EXCEPTION":
            findings.append(
                model.Finding(
                    rule=RULE_VIOLATION_EXCEPTION,
                    severity=model.Severity.LOW,
                    resource=workload,
                    message=(
                        f"{len(group)} excepted {category} violations on "
                        f"{subject} (state EXCEPTION)."
                    ),
                    remediation=(
                        "Review active Assured Workloads violation exceptions "
                        "to confirm they remain justified and time-bounded; "
                        f"see {_OPS_DOC}."
                    ),
                )
            )
            continue
        unacknowledged = [v for v in group if not v["acknowledged"]]
        findings.append(
            model.Finding(
                rule=RULE_VIOLATION,
                severity=(
                    model.Severity.HIGH
                    if unacknowledged
                    else model.Severity.MEDIUM
                ),
                resource=workload,
                message=(
                    f"{len(group)} unresolved {category} violations on "
                    f"{subject} ({len(unacknowledged)} unacknowledged)."
                ),
                remediation=(
                    "Fix the parent org policy violation first, then "
                    f"acknowledge historical child violations; see {_OPS_DOC}."
                ),
            )
        )
    return findings


def _update_summary(doc: audit_api.Json) -> dict:
    details = (doc.get("details") or {}).get("orgPolicyUpdate") or {}
    suggested = details.get("suggestedPolicy") or {}
    applied = details.get("appliedPolicy") or {}
    return {
        "name": str(doc.get("name") or ""),
        "state": str(doc.get("state") or ""),
        "create_time": str(doc.get("createTime") or ""),
        "constraint": str(
            suggested.get("constraint") or applied.get("constraint") or ""
        ),
        "resource": str(
            suggested.get("resource") or applied.get("resource") or ""
        ),
    }


def _read_workload(
    ctx: context.Context, doc: audit_api.Json, location: str
) -> context.Partial:
    partial = context.Partial()
    summary = _workload_summary(doc, location)
    name = summary["name"]
    try:
        raw = ctx.api.list_violations(name, ctx.options.violation_limit)
    except api.CloudError as error:
        partial.error("violations.list", name, error)
        raw = None
    if raw is not None:
        violations = [_violation_summary(v) for v in raw]
        summary["violation_counts"] = dict(
            sorted(collections.Counter(v["state"] for v in violations).items())
        )
        summary["violations"] = violations
        if len(raw) >= ctx.options.violation_limit:
            partial.warning(
                f"{name}: read the first {ctx.options.violation_limit} "
                "violations only; raise --violation-limit to read more."
            )
        partial.findings.extend(_violation_findings(name, violations))
    try:
        updates = [
            _update_summary(u) for u in ctx.api.list_workload_updates(name)
        ]
    except api.CloudError as error:
        partial.error("updates.list", name, error)
        updates = None
    if updates is not None:
        summary["updates"] = updates
        for update in updates:
            if update["state"] != "AVAILABLE":
                continue
            target = update["constraint"] or "an organization policy"
            partial.findings.append(
                model.Finding(
                    rule=RULE_UPDATE,
                    severity=model.Severity.MEDIUM,
                    resource=update["name"] or name,
                    message=(
                        f"Assured Workloads suggests an update to {target}"
                        + (
                            f" on {update['resource']}."
                            if update["resource"]
                            else "."
                        )
                    ),
                    remediation=(
                        "Mirror the suggested policy in Terraform before "
                        f"applying the update; see {_OPS_DOC}."
                    ),
                )
            )
    partial.data = summary
    return partial


def collect(ctx: context.Context) -> model.CollectorResult:
    """Lists workloads per location, then their violations and updates."""
    result = model.CollectorResult(NAME)
    pending: list[tuple[audit_api.Json, str]] = []
    for location in ctx.options.aw_locations:
        try:
            workloads = ctx.api.list_workloads(ctx.options.org_id, location)
        except api.ApiDisabledError as error:
            if error.service in ("assuredworkloads.googleapis.com", "unknown"):
                result.warning(
                    "Assured Workloads API is disabled on quota project "
                    f"{error.project} for location {location}; skipping "
                    "Assured Workloads checks."
                )
                continue
            result.error(
                "workloads.list",
                f"organizations/{ctx.options.org_id}/locations/{location}",
                error,
            )
            continue
        except api.CloudError as error:
            result.error(
                "workloads.list",
                f"organizations/{ctx.options.org_id}/locations/{location}",
                error,
            )
            continue
        pending.extend((doc, location) for doc in workloads)
    reads = context.fan_out(
        pending,
        lambda item: _read_workload(ctx, item[0], item[1]),
        ctx.options.workers,
    )
    summaries = []
    for read in reads:
        read.merge_into(result)
        summaries.append(read.data)
    result.data = {"workloads": summaries}
    if not summaries and not result.errors and not result.warnings:
        result.notes.append(
            "No workloads found in "
            f"{', '.join(ctx.options.aw_locations)}. Pass --aw-location with "
            "the location each workload was created in, such as us."
        )
    elif summaries:
        result.notes.append(
            "Queried Assured Workloads locations: "
            f"{', '.join(ctx.options.aw_locations)}; pass --aw-location to "
            "check other locations."
        )
    return result
