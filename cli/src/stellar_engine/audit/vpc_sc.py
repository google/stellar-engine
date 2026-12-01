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

"""VPC Service Controls perimeters, dry-run drift, and violations.

`status` is the enforced configuration and `spec` the dry-run one. A
perimeter only carries its own `spec` when `useExplicitDryRunSpec` is
true; otherwise the dry-run configuration equals the enforced one. With
`--log-days`, the collector reads VPC Service Controls entries from the
Policy Denied audit log of the `--project` projects through the `_Default`
bucket and separates enforced denials from dry-run ones.
"""

import collections
import json
from typing import Any

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import context
from stellar_engine.audit import iam_deny
from stellar_engine.audit import model
from stellar_engine.gcp import api

NAME = "vpc-sc"
RULE_WILDCARD = "vpc_sc.rule.wildcard"
RULE_DRY_RUN = "vpc_sc.dry_run.differs"
RULE_NO_SERVICES = "vpc_sc.perimeter.no_restricted_services"
RULE_OUTSIDE_PERIMETER = "vpc_sc.project.outside_perimeter"
RULE_VIOLATIONS = "vpc_sc.violations.enforced"
RULE_DRY_RUN_VIOLATIONS = "vpc_sc.violations.dry_run"
_WILDCARD_IDENTITY_TYPES = {
    "ANY_IDENTITY": "any identity",
    "ANY_USER_ACCOUNT": "any user account",
    "ANY_SERVICE_ACCOUNT": "any service account",
}
_AUDIT_TYPE = (
    "type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata"
)
_DOC = "https://cloud.google.com/vpc-service-controls/docs/ingress-egress-rules"


def _wildcards(rule: audit_api.Json, direction: str) -> list[str]:
    """Returns the wildcard parts of one ingress or egress policy."""
    source = rule.get(f"{direction}From") or {}
    target = rule.get(f"{direction}To") or {}
    parts = []
    identity_label = _WILDCARD_IDENTITY_TYPES.get(
        str(source.get("identityType") or "")
    )
    if identity_label:
        parts.append(identity_label)
    if any(
        s.get("accessLevel") == "*" or s.get("resource") == "*"
        for s in source.get("sources") or []
        if isinstance(s, dict)
    ):
        parts.append("any source")
    if "*" in (target.get("resources") or []):
        parts.append("any resource")
    if "*" in (target.get("externalResources") or []):
        parts.append("any external resource")
    if any(o.get("serviceName") == "*" for o in target.get("operations") or []):
        parts.append("any service")
    return parts


def _canonical(value: Any) -> Any:
    if isinstance(value, dict):
        cleaned = {key: _canonical(val) for key, val in sorted(value.items())}
        return {
            key: val
            for key, val in cleaned.items()
            if val not in (None, [], {})
        }
    if isinstance(value, list):
        items = [_canonical(item) for item in value]
        return sorted(items, key=lambda item: json.dumps(item, sort_keys=True))
    return value


def _rule_diff(
    enforced_rules: list[Any], dry_run_rules: list[Any]
) -> dict[str, Any] | None:
    enforced_norm = [_canonical(rule) for rule in enforced_rules]
    dry_run_norm = [_canonical(rule) for rule in dry_run_rules]
    enforced_counts = collections.Counter(
        json.dumps(rule, sort_keys=True) for rule in enforced_norm
    )
    dry_run_counts = collections.Counter(
        json.dumps(rule, sort_keys=True) for rule in dry_run_norm
    )
    if enforced_counts == dry_run_counts:
        return None
    added: list[Any] = []
    for key, count in sorted(dry_run_counts.items()):
        extra = count - enforced_counts[key]
        if extra > 0:
            added.extend([json.loads(key)] * extra)
    removed: list[Any] = []
    for key, count in sorted(enforced_counts.items()):
        missing = count - dry_run_counts[key]
        if missing > 0:
            removed.extend([json.loads(key)] * missing)
    return {
        "enforced": len(enforced_rules),
        "dry_run": len(dry_run_rules),
        "added": added,
        "removed": removed,
    }


def _config_summary(config: audit_api.Json) -> dict:
    vpc = config.get("vpcAccessibleServices") or {}
    return {
        "resources": sorted(config.get("resources") or []),
        "restricted_services": sorted(config.get("restrictedServices") or []),
        "access_levels": sorted(config.get("accessLevels") or []),
        "vpc_accessible_services_restricted": bool(
            vpc.get("enableRestriction")
        ),
        "vpc_accessible_services_allowed": sorted(
            vpc.get("allowedServices") or []
        ),
        "ingress_policies": len(config.get("ingressPolicies") or []),
        "egress_policies": len(config.get("egressPolicies") or []),
    }


def _diff(
    status: dict,
    spec: dict,
    status_doc: audit_api.Json,
    spec_doc: audit_api.Json,
) -> dict:
    diff: dict[str, Any] = {}
    for key in ("resources", "restricted_services", "access_levels"):
        added = sorted(set(spec[key]) - set(status[key]))
        removed = sorted(set(status[key]) - set(spec[key]))
        if added or removed:
            diff[key] = {"added": added, "removed": removed}
    enforced_vpc = {
        "enable_restriction": status["vpc_accessible_services_restricted"],
        "allowed_services": status["vpc_accessible_services_allowed"],
    }
    dry_run_vpc = {
        "enable_restriction": spec["vpc_accessible_services_restricted"],
        "allowed_services": spec["vpc_accessible_services_allowed"],
    }
    if enforced_vpc != dry_run_vpc:
        diff["vpc_accessible_services"] = {
            "enforced": enforced_vpc,
            "dry_run": dry_run_vpc,
        }
    for doc_key, summary_key in (
        ("ingressPolicies", "ingress_policies"),
        ("egressPolicies", "egress_policies"),
    ):
        changed = _rule_diff(
            list(status_doc.get(doc_key) or []),
            list(spec_doc.get(doc_key) or []),
        )
        if changed is not None:
            diff[summary_key] = changed
    return diff


def _rule_findings(
    name: str, config: audit_api.Json, mode: str
) -> list[model.Finding]:
    findings = []
    for direction in ("ingress", "egress"):
        for index, rule in enumerate(config.get(f"{direction}Policies") or []):
            parts = _wildcards(rule, direction)
            if not parts:
                continue
            any_identity = any(
                part in _WILDCARD_IDENTITY_TYPES.values() for part in parts
            )
            broad = any_identity and (
                "any source" in parts
                or "any resource" in parts
                or "any external resource" in parts
            )
            severity = (
                model.Severity.HIGH
                if broad and mode == "enforced"
                else model.Severity.MEDIUM
                if mode == "enforced"
                else model.Severity.LOW
            )
            findings.append(
                model.Finding(
                    rule=RULE_WILDCARD,
                    severity=severity,
                    resource=name,
                    message=(
                        f"The {mode} {direction} rule {index + 1} allows "
                        f"{', '.join(parts)}."
                    ),
                    remediation=(
                        "Name the identities, sources, resources, and "
                        f"methods the rule needs; see {_DOC}."
                    ),
                )
            )
    return findings


def _perimeter(doc: audit_api.Json) -> tuple[dict, list[model.Finding]]:
    name = str(doc.get("name", ""))
    status_doc = doc.get("status") or {}
    status = _config_summary(status_doc)
    explicit = bool(doc.get("useExplicitDryRunSpec"))
    summary: dict = {
        "name": name,
        "title": doc.get("title", ""),
        "perimeter_type": doc.get("perimeterType", "PERIMETER_TYPE_REGULAR"),
        "use_explicit_dry_run_spec": explicit,
        "enforced": status,
    }
    findings = _rule_findings(name, status_doc, "enforced")
    regular = summary["perimeter_type"] != "PERIMETER_TYPE_BRIDGE"
    if regular and status["resources"] and not status["restricted_services"]:
        findings.append(
            model.Finding(
                rule=RULE_NO_SERVICES,
                severity=model.Severity.LOW,
                resource=name,
                message="The enforced perimeter restricts no services.",
                remediation=(
                    "Add the services that hold regulated data to "
                    "restricted_services."
                ),
            )
        )
    if explicit:
        spec_doc = doc.get("spec") or {}
        spec = _config_summary(spec_doc)
        summary["dry_run"] = spec
        diff = _diff(status, spec, status_doc, spec_doc)
        summary["dry_run_diff"] = diff
        findings.extend(_rule_findings(name, spec_doc, "dry-run"))
        if diff:
            findings.append(
                model.Finding(
                    rule=RULE_DRY_RUN,
                    severity=model.Severity.LOW,
                    resource=name,
                    message=(
                        "The dry-run configuration differs from the enforced "
                        f"one in {', '.join(sorted(diff))}."
                    ),
                    remediation=(
                        "Review the dry-run violations, then enforce or "
                        "discard the dry-run configuration."
                    ),
                )
            )
    return summary, findings


def _violations(
    ctx: context.Context, buckets: list[dict], result: model.CollectorResult
) -> None:
    names = iam_deny.view_names(buckets, iam_deny.DEFAULT_BUCKET)
    if not names:
        result.notes.append(
            "No --project was given, so VPC Service Controls logs were not "
            "read."
        )
        return
    log_filter = (
        'logName:"cloudaudit.googleapis.com%2Fpolicy" AND '
        f'protoPayload.metadata."@type"="{_AUDIT_TYPE}" AND '
        f'timestamp>="{iam_deny.since(ctx.options.log_days)}"'
    )
    try:
        entries = ctx.api.list_log_entries(
            names, log_filter, ctx.options.log_limit
        )
    except api.CloudError as error:
        result.error("entries.list", ",".join(names), error)
        return
    if len(entries) >= ctx.options.log_limit:
        result.warning(
            f"VPC Service Controls log query read the first "
            f"{ctx.options.log_limit} entries only; raise --log-limit to "
            "read more."
        )
    counts: dict[tuple[bool, str, str], int] = collections.Counter()
    for entry in entries:
        payload = entry.get("protoPayload") or {}
        metadata = payload.get("metadata") or {}
        counts[
            (
                bool(metadata.get("dryRun")),
                str(metadata.get("violationReason", "")),
                str(payload.get("serviceName", "")),
            )
        ] += 1
    result.data["violations"] = {
        "views": names,
        "entries": len(entries),
        "groups": [
            {
                "dry_run": dry_run,
                "reason": reason,
                "service": service,
                "count": count,
            }
            for (dry_run, reason, service), count in sorted(counts.items())
        ],
    }
    enforced = sum(c for (dry, _, _), c in counts.items() if not dry)
    dry_run = sum(c for (dry, _, _), c in counts.items() if dry)
    days = ctx.options.log_days
    if enforced:
        result.findings.append(
            model.Finding(
                rule=RULE_VIOLATIONS,
                severity=model.Severity.MEDIUM,
                resource=",".join(names),
                message=(
                    f"Enforced perimeters denied {enforced} requests in the "
                    f"last {days} days."
                ),
                remediation=(
                    "Review each denial and add a scoped ingress or egress "
                    "rule only for legitimate traffic."
                ),
            )
        )
    if dry_run:
        result.findings.append(
            model.Finding(
                rule=RULE_DRY_RUN_VIOLATIONS,
                severity=model.Severity.LOW,
                resource=",".join(names),
                message=(
                    f"The dry-run configuration would have denied {dry_run} "
                    f"requests in the last {days} days."
                ),
                remediation=(
                    "Fix or allow that traffic before enforcing the dry-run "
                    "configuration."
                ),
            )
        )


def _read_buckets(ctx: context.Context, result: model.CollectorResult) -> list:
    explicit = [p.name for p in ctx.projects if p.explicit]
    buckets = []
    for parent in explicit:
        try:
            listed = ctx.api.list_log_buckets(parent)
        except api.CloudError as error:
            result.error("buckets.list", parent, error)
            continue
        location = ""
        for bucket in listed:
            name = str(bucket.get("name", ""))
            if name.endswith(f"/buckets/{iam_deny.DEFAULT_BUCKET}"):
                location = iam_deny.bucket_location(name)
        if not location:
            result.warning(
                f"{parent}: no _Default log bucket was found; VPC Service "
                "Controls violation query falls back to the project scope and "
                "misses entries routed only to a custom log bucket."
            )
        buckets.append({"parent": parent, "default_location": location})
    return buckets


def collect(ctx: context.Context) -> model.CollectorResult:
    """Inventories perimeters and, with `--log-days`, their violations."""
    result = model.CollectorResult(NAME)
    try:
        policies = ctx.api.list_access_policies(ctx.options.org_id)
    except api.ApiDisabledError as error:
        if error.service in ("accesscontextmanager.googleapis.com", "unknown"):
            result.warning(
                "Access Context Manager API is disabled on quota project "
                f"{error.project}; skipping VPC Service Controls perimeter "
                "checks."
            )
            result.data = {"access_policies": []}
            if ctx.options.log_days > 0:
                _violations(ctx, _read_buckets(ctx, result), result)
            return result
        result.error(
            "accessPolicies.list", f"organizations/{ctx.options.org_id}", error
        )
        return result
    except api.CloudError as error:
        result.error(
            "accessPolicies.list", f"organizations/{ctx.options.org_id}", error
        )
        return result
    summaries = []
    protected: set[str] = set()
    for policy in policies:
        policy_name = str(policy.get("name", ""))
        try:
            perimeters = ctx.api.list_perimeters(policy_name)
        except api.CloudError as error:
            result.error("servicePerimeters.list", policy_name, error)
            continue
        entries = []
        for doc in perimeters:
            summary, findings = _perimeter(doc)
            entries.append(summary)
            result.findings.extend(findings)
            if summary["perimeter_type"] != "PERIMETER_TYPE_BRIDGE":
                protected.update(summary["enforced"]["resources"])
        summaries.append(
            {
                "name": policy_name,
                "title": policy.get("title", ""),
                "scopes": list(policy.get("scopes") or []),
                "perimeters": entries,
            }
        )
    result.data = {"access_policies": summaries}
    if not result.errors and ctx.projects:
        outside = sorted(
            p.project_id
            for p in ctx.projects
            if f"projects/{p.number}" not in protected
        )
        result.data["projects_outside_enforced_perimeters"] = outside
        if outside:
            result.findings.append(
                model.Finding(
                    rule=RULE_OUTSIDE_PERIMETER,
                    severity=model.Severity.MEDIUM,
                    resource=f"organizations/{ctx.options.org_id}",
                    message=(
                        f"{len(outside)} project(s) are outside enforced VPC "
                        f"Service Controls perimeters: {', '.join(outside)}."
                    ),
                    remediation=(
                        "Add each regulated project to an enforced service "
                        "perimeter or confirm it is intentionally excluded."
                    ),
                )
            )
    if ctx.options.log_days > 0:
        _violations(ctx, _read_buckets(ctx, result), result)
    return result
