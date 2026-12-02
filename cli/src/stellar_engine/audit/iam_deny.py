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

"""IAM Deny policies, `_Required` log buckets, and deny impact from logs.

Deny policies are listed on the organization, every walked folder, and the
`--project` projects. The list call returns metadata only, so each policy
is read again to summarize its rules. The `_Required` bucket holds Admin
Activity audit logs; with `--log-days`, the collector reads them through
that bucket's `_AllLogs` view and reports principals that changed Logging,
Pub/Sub, or Secret Manager configuration but are not a direct exception of
a deny rule that blocks permissions of that service.
"""

import collections
from collections.abc import Mapping
import dataclasses
import datetime
import re

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import context
from stellar_engine.audit import model
from stellar_engine.gcp import api

NAME = "iam-deny"
RULE_NO_EXCEPTIONS = "iam_deny.rule.no_exception_principals"
RULE_REQUIRED_BUCKET = "logging.required_bucket.missing"
RULE_ACTOR = "iam_deny.actor.not_excepted"
REQUIRED_BUCKET = "_Required"
DEFAULT_BUCKET = "_Default"
_CRM = "cloudresourcemanager.googleapis.com/"
_PUBLIC = "principalSet://goog/public:all"
_SUBJECT_PREFIX = "principal://goog/subject/"
_SA_PREFIX = "principal://iam.googleapis.com/projects/"
_GROUP_PREFIX = "principalSet://goog/group/"
_DOMAIN_PREFIX = "principalSet://goog/domain/"
_SERVICE_AGENT_PREFIX = "principalSet://cloudresourcemanager.googleapis.com/"
_SERVICE_AGENT_SUFFIX = "/type/ServiceAgent"
_SERVICE_AGENT_DOMAIN_RE = re.compile(
    r"^gcp-(?:sa|ri)-[a-z0-9-]+\.iam\.gserviceaccount\.com$"
)
_SERVICE_AGENT_LOCAL_RE = re.compile(
    r"^(?:(?:service-(?:(?P<kind>org|folder)-|p)?|bq-|project-)"
    r"(?P<prefixed>[0-9]+)|(?P<plain>[0-9]+))$"
)
_SERVICE_AGENT_DOMAINS = frozenset(
    {
        "bigquery-encryption.iam.gserviceaccount.com",
        "cloud-filer.iam.gserviceaccount.com",
        "cloud-memcache-sa.iam.gserviceaccount.com",
        "cloud-ml.iam.gserviceaccount.com",
        "cloud-redis.iam.gserviceaccount.com",
        "cloud-tpu.iam.gserviceaccount.com",
        "cloudbuild.gserviceaccount.com",
        "cloudcomposer-accounts.iam.gserviceaccount.com",
        "cloudservices.gserviceaccount.com",
        "compute-system.iam.gserviceaccount.com",
        "container-analysis.iam.gserviceaccount.com",
        "container-engine-robot.iam.gserviceaccount.com",
        "containerregistry.iam.gserviceaccount.com",
        "dataflow-service-producer-prod.iam.gserviceaccount.com",
        "dataproc-accounts.iam.gserviceaccount.com",
        "dlp-api.iam.gserviceaccount.com",
        "firebase-rules.iam.gserviceaccount.com",
        "gae-api-prod.iam.gserviceaccount.com",
        "gcf-admin-robot.iam.gserviceaccount.com",
        "gcp-gae-service.iam.gserviceaccount.com",
        "remotebuildexecution.iam.gserviceaccount.com",
        "serverless-robot-prod.iam.gserviceaccount.com",
        "service-consumer-management.iam.gserviceaccount.com",
        "service-networking.iam.gserviceaccount.com",
        "storage-transfer-service.iam.gserviceaccount.com",
    }
)
WATCHED_SERVICES = (
    "logging.googleapis.com",
    "pubsub.googleapis.com",
    "secretmanager.googleapis.com",
)


def _service_agent_container(email: str) -> tuple[bool, str | None]:
    """Returns `(is_service_agent, container_name)` for an actor email."""
    local, sep, domain = email.lower().partition("@")
    if not sep or (
        domain not in _SERVICE_AGENT_DOMAINS
        and not _SERVICE_AGENT_DOMAIN_RE.fullmatch(domain)
    ):
        return False, None
    match = _SERVICE_AGENT_LOCAL_RE.fullmatch(local)
    container: str | None = None
    if match is not None:
        if match.group("plain") and domain in (
            "cloudservices.gserviceaccount.com",
            "cloudbuild.gserviceaccount.com",
        ):
            container = f"projects/{match.group('plain')}"
        elif match.group("prefixed"):
            number = match.group("prefixed")
            prefix_map = {"org": "organizations", "folder": "folders"}
            scope = prefix_map.get(match.group("kind") or "", "projects")
            container = f"{scope}/{number}"
    return True, container


def _service_agent_matches(
    email: str,
    principal: str,
    project_ancestors: Mapping[str, set[str]] | None,
) -> bool:
    is_sa, agent_container = _service_agent_container(email)
    if not is_sa or agent_container is None:
        return False
    set_container = principal.removeprefix(_SERVICE_AGENT_PREFIX).removesuffix(
        _SERVICE_AGENT_SUFFIX
    )
    if set_container == agent_container:
        return True
    if set_container.startswith("projects/"):
        return False
    if project_ancestors is not None and agent_container in project_ancestors:
        return set_container in project_ancestors[agent_container]
    return False


def _principal_matches(
    principal: str,
    email: str,
    project_ancestors: Mapping[str, set[str]] | None,
) -> bool:
    if principal.startswith("deleted:"):
        return False
    target = email.lower()
    _, _, actor_domain = target.partition("@")
    lowered = principal.lower()
    if lowered == _PUBLIC.lower():
        return True
    if lowered == f"{_SUBJECT_PREFIX}{target}":
        return True
    if principal.startswith(_SA_PREFIX):
        parts = principal.split("/")
        if (
            len(parts) == 7  # noqa: PLR2004
            and parts[5] == "serviceAccounts"
            and parts[6].lower() == target
        ):
            return True
    if principal.startswith(_DOMAIN_PREFIX):
        domain = principal.removeprefix(_DOMAIN_PREFIX).lower()
        if domain and actor_domain == domain:
            return True
    return bool(
        principal.startswith(_SERVICE_AGENT_PREFIX)
        and principal.endswith(_SERVICE_AGENT_SUFFIX)
        and _service_agent_matches(target, principal, project_ancestors)
    )


def _permission_matches_method(
    permission: str, service: str, method_name: str
) -> bool:
    perm_service, sep, perm_rest = permission.partition("/")
    if not sep or perm_service != service:
        return False
    if not method_name or perm_rest == "*":
        return True
    method_lower = method_name.lower()
    rest_lower = perm_rest.lower()
    if method_lower == rest_lower or method_lower.endswith(f".{rest_lower}"):
        return True
    perm_res, _, perm_verb = rest_lower.rpartition(".")
    short = method_lower.rsplit(".", 1)[-1]
    stem = perm_res.rstrip("s")
    if perm_verb == "*":
        return bool(stem and stem in short)
    if not perm_verb or not short.startswith(perm_verb):
        return False
    remainder = short.removeprefix(perm_verb)
    return (
        not remainder
        or not perm_res
        or (bool(stem) and stem in remainder)
        or remainder in perm_res
    )


@dataclasses.dataclass(frozen=True)
class DenyRule:
    """The parts of one deny rule that the audit compares."""

    policy: str
    denied_principals: tuple[str, ...]
    exception_principals: tuple[str, ...]
    denied_permissions: tuple[str, ...]
    condition: str
    attachment_point: str = ""

    @property
    def services(self) -> set[str]:
        """Returns the services whose permissions the rule denies."""
        return {
            permission.partition("/")[0]
            for permission in self.denied_permissions
            if "/" in permission
        }

    @property
    def active_exceptions(self) -> tuple[str, ...]:
        """Returns exception principals that are not soft-deleted."""
        return tuple(
            p for p in self.exception_principals if not p.startswith("deleted:")
        )

    @property
    def group_exceptions(self) -> tuple[str, ...]:
        """Returns active Google Group exception principal sets."""
        return tuple(
            p for p in self.active_exceptions if p.startswith(_GROUP_PREFIX)
        )

    def denies_principal(
        self,
        email: str,
        project_ancestors: Mapping[str, set[str]] | None = None,
    ) -> bool:
        """Returns whether a principal email is targeted by deniedPrincipals."""
        return any(
            _principal_matches(principal, email, project_ancestors)
            for principal in self.denied_principals
        )

    def matches_method(self, service: str, method_name: str) -> bool:
        """Returns whether any denied permission covers `(service, method)`."""
        return any(
            _permission_matches_method(permission, service, method_name)
            for permission in self.denied_permissions
        )

    def excepts(
        self,
        email: str,
        project_ancestors: Mapping[str, set[str]] | None = None,
    ) -> bool:
        """Returns whether a principal email is directly excepted."""
        return any(
            _principal_matches(principal, email, project_ancestors)
            for principal in self.active_exceptions
        )


def attachment_points(ctx: context.Context) -> list[str]:
    """Returns the org, the walked folders, and the explicit projects."""
    points = [f"organizations/{ctx.options.org_id}"]
    points.extend(
        folder.name
        for folder in ctx.folders
        if folder.name.startswith("folders/")
    )
    points.extend(p.name for p in ctx.projects if p.explicit)
    return list(dict.fromkeys(points))


def _rules(
    policy: audit_api.Json, attachment_point: str = ""
) -> list[DenyRule]:
    rules = []
    for wrapper in policy.get("rules") or []:
        rule = wrapper.get("denyRule") or {}
        rules.append(
            DenyRule(
                policy=str(policy.get("name", "")),
                denied_principals=tuple(rule.get("deniedPrincipals") or []),
                exception_principals=tuple(
                    rule.get("exceptionPrincipals") or []
                ),
                denied_permissions=tuple(rule.get("deniedPermissions") or []),
                condition=str(
                    (rule.get("denialCondition") or {}).get("expression", "")
                ),
                attachment_point=attachment_point,
            )
        )
    return rules


def _read_point(ctx: context.Context, point: str) -> context.Partial:
    partial = context.Partial()
    try:
        listed = ctx.api.list_deny_policies(f"{_CRM}{point}")
    except api.CloudError as error:
        partial.error("policies.list", point, error)
        return partial
    policies = []
    rules: list[DenyRule] = []
    for meta in listed:
        name = str(meta.get("name", ""))
        try:
            policy = ctx.api.get_deny_policy(name) or meta
        except api.CloudError as error:
            partial.error("policies.get", name, error)
            continue
        policy_rules = _rules(policy, attachment_point=point)
        rules.extend(policy_rules)
        policies.append(
            {
                "name": name,
                "display_name": policy.get("displayName", ""),
                "rules": [
                    {
                        "denied_principals": list(r.denied_principals),
                        "exception_principals": list(r.exception_principals),
                        "denied_permissions": len(r.denied_permissions),
                        "services": sorted(r.services),
                        "condition": r.condition,
                    }
                    for r in policy_rules
                ],
            }
        )
        for rule in policy_rules:
            if _PUBLIC in rule.denied_principals and not (
                rule.active_exceptions
            ):
                partial.findings.append(
                    model.Finding(
                        rule=RULE_NO_EXCEPTIONS,
                        severity=model.Severity.LOW,
                        resource=name,
                        message=(
                            "A deny rule denies every principal and lists no "
                            "exception principals."
                        ),
                        remediation=(
                            "Confirm a break-glass path, such as an "
                            "exception group or a tag condition."
                        ),
                    )
                )
    partial.data = ({"attachment_point": point, "policies": policies}, rules)
    return partial


def _bucket_parents(ctx: context.Context) -> list[str]:
    parents = [f"organizations/{ctx.options.org_id}"]
    parents.extend(p.name for p in ctx.projects if p.explicit)
    return parents


def _read_buckets(ctx: context.Context, parent: str) -> context.Partial:
    partial = context.Partial()
    try:
        buckets = ctx.api.list_log_buckets(parent)
    except api.CloudError as error:
        partial.error("buckets.list", parent, error)
        return partial
    found = {}
    for bucket in buckets:
        name = str(bucket.get("name", ""))
        bucket_id = name.rpartition("/")[2]
        if bucket_id in (REQUIRED_BUCKET, DEFAULT_BUCKET):
            # Names read `<parent>/locations/<location>/buckets/<id>`.
            found[bucket_id] = bucket_location(name)
    if REQUIRED_BUCKET not in found:
        partial.findings.append(
            model.Finding(
                rule=RULE_REQUIRED_BUCKET,
                severity=model.Severity.LOW,
                resource=parent,
                message="No _Required log bucket is visible.",
                remediation=(
                    "Grant roles/logging.viewer on the resource, then rerun; "
                    "every project, folder, and organization has one."
                ),
            )
        )
    partial.data = {
        "parent": parent,
        "required_location": found.get(REQUIRED_BUCKET, ""),
        "default_location": found.get(DEFAULT_BUCKET, ""),
    }
    return partial


def bucket_location(name: str) -> str:
    """Returns the location segment of a log bucket name, or empty."""
    _, sep, rest = name.partition("/locations/")
    return rest.partition("/")[0] if sep else ""


def view_names(buckets: list[dict], bucket_id: str) -> list[str]:
    """Returns the log view to read in each project for a bucket.

    Reading through the discovered bucket location works when the bucket
    is regional, where a plain project query can miss entries. The
    `_Required` bucket has only the `_AllLogs` view. For `_Default`, the
    `_Default` view excludes Data Access logs, so Logs Viewer suffices.
    """
    if bucket_id == REQUIRED_BUCKET:
        key, view = "required_location", "_AllLogs"
    else:
        key, view = "default_location", "_Default"
    names = []
    for bucket in buckets:
        parent = bucket["parent"]
        if not parent.startswith("projects/"):
            continue
        location = bucket.get(key) or ""
        if location:
            names.append(
                f"{parent}/locations/{location}/buckets/{bucket_id}"
                f"/views/{view}"
            )
        else:
            names.append(parent)
    return names


def since(days: int) -> str:
    """Returns the RFC 3339 timestamp `days` days ago."""
    moment = datetime.datetime.now(datetime.UTC) - datetime.timedelta(days)
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def _ancestry(
    ctx: context.Context,
) -> tuple[dict[str, set[str]], dict[str, set[str]]]:
    """Returns project ancestors by project ID and by container name."""
    org_node = f"organizations/{ctx.options.org_id}"
    parents = {folder.name: folder.parent for folder in ctx.folders}

    def chain(start: str) -> set[str]:
        nodes = {org_node}
        current = start
        seen: set[str] = set()
        while current and current not in seen:
            seen.add(current)
            nodes.add(current)
            current = parents.get(current, "")
        return nodes

    by_id: dict[str, set[str]] = {}
    by_container: dict[str, set[str]] = {
        folder.name: chain(folder.name) for folder in ctx.folders
    }
    for project in ctx.projects:
        nodes = chain(project.parent)
        nodes.add(project.name)
        if project.number:
            number_name = f"projects/{project.number}"
            nodes.add(number_name)
            by_container[number_name] = nodes
        by_id[project.project_id] = nodes
    return by_id, by_container


def _entry_project(
    entry: audit_api.Json, queried_projects: list[str]
) -> str | None:
    labels = (entry.get("resource") or {}).get("labels") or {}
    if labels.get("project_id"):
        return str(labels["project_id"])
    log_name = str(entry.get("logName", ""))
    if log_name.startswith("projects/"):
        parts = log_name.split("/")
        if len(parts) >= 2 and parts[1]:  # noqa: PLR2004
            return parts[1]
    if len(queried_projects) == 1:
        return queried_projects[0]
    return None


def _emit_actor_results(
    log_days: int,
    pending_notes: Mapping[
        tuple[str, str, str, str, tuple[str, ...], str], int
    ],
    pending_findings: Mapping[tuple[str, str, str], dict[str, object]],
    result: model.CollectorResult,
) -> None:
    for (
        email,
        service,
        target,
        policy,
        groups,
        condition,
    ), count in sorted(pending_notes.items()):
        cond_suffix = f" (conditional: {condition})" if condition else ""
        result.notes.append(
            f"{email} made {count} {service} changes on {target}; "
            f"not directly excepted on {policy}{cond_suffix}. "
            f"Verify membership in {', '.join(groups)}."
        )
    for (email, service, policy), record in sorted(pending_findings.items()):
        total = int(record["count"])  # type: ignore[arg-type]
        condition = str(record["condition"])
        groups_obj = record["groups"]
        groups_tuple = groups_obj if isinstance(groups_obj, tuple) else ()
        cond_clause = f" Rule applies when {condition}." if condition else ""
        group_clause = (
            f" Verify membership in {', '.join(groups_tuple)}."
            if groups_tuple
            else ""
        )
        result.findings.append(
            model.Finding(
                rule=RULE_ACTOR,
                severity=model.Severity.MEDIUM,
                resource=policy,
                message=(
                    f"{email} made {total} {service} configuration changes "
                    f"in the last {log_days} days and is not "
                    "a direct exception of a deny rule that blocks that "
                    f"service.{cond_clause}{group_clause}"
                ),
                remediation=(
                    "Add the principal or its group to "
                    "exception_principals, or confirm it reaches the "
                    "change through a group that is already excepted."
                ),
            )
        )


def _actor_findings(
    ctx: context.Context,
    buckets: list[dict],
    rules: list[DenyRule],
    result: model.CollectorResult,
) -> None:
    names = view_names(buckets, REQUIRED_BUCKET)
    if not names:
        result.notes.append(
            "No --project was given, so Admin Activity logs were not read."
        )
        return
    services = " OR ".join(f'"{s}"' for s in WATCHED_SERVICES)
    log_filter = (
        'logName:"cloudaudit.googleapis.com%2Factivity" AND '
        f"protoPayload.serviceName=({services}) AND "
        f'timestamp>="{since(ctx.options.log_days)}"'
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
            f"Admin Activity log query read the first "
            f"{ctx.options.log_limit} entries only; raise --log-limit to "
            "read more."
        )
    queried_projects = [
        bucket["parent"].removeprefix("projects/")
        for bucket in buckets
        if bucket["parent"].startswith("projects/")
    ]
    actors: dict[tuple[str, str], int] = collections.Counter()
    scoped_actors: dict[tuple[str | None, str, str, str], int] = (
        collections.Counter()
    )
    for entry in entries:
        payload = entry.get("protoPayload") or {}
        email = (payload.get("authenticationInfo") or {}).get(
            "principalEmail", ""
        )
        service = payload.get("serviceName", "")
        method = str(payload.get("methodName") or "")
        if email and service:
            actors[(email, service)] += 1
            project_id = _entry_project(entry, queried_projects)
            scoped_actors[(project_id, email, service, method)] += 1
    result.data["admin_activity"] = {
        "views": names,
        "entries": len(entries),
        "actors": [
            {"principal": email, "service": service, "changes": count}
            for (email, service), count in sorted(actors.items())
        ],
    }
    by_id, by_container = _ancestry(ctx)
    org_node = f"organizations/{ctx.options.org_id}"
    all_queried_ancestors: set[str] = {org_node}
    for project_id in queried_projects:
        all_queried_ancestors.update(
            by_id.get(project_id, {f"projects/{project_id}", org_node})
        )
    pending_notes: dict[
        tuple[str, str, str, str, tuple[str, ...], str], int
    ] = collections.Counter()
    pending_findings: dict[tuple[str, str, str], dict[str, object]] = {}
    for (project_id, email, service, method), count in sorted(
        scoped_actors.items(), key=lambda item: (item[0][0] or "", *item[0][1:])
    ):
        applicable_points = (
            by_id.get(project_id, {f"projects/{project_id}", org_node})
            if project_id is not None
            else all_queried_ancestors
        )
        blocking = [
            rule
            for rule in rules
            if rule.matches_method(service, method)
            and rule.denies_principal(email, project_ancestors=by_container)
            and (
                not rule.attachment_point
                or rule.attachment_point in applicable_points
            )
        ]
        is_service_account = email.lower().endswith(".gserviceaccount.com")
        for rule in blocking:
            if rule.excepts(email, project_ancestors=by_container):
                continue
            groups = rule.group_exceptions
            if groups and not is_service_account:
                target = project_id or "queried projects"
                note_key = (
                    email,
                    service,
                    target,
                    rule.policy,
                    groups,
                    rule.condition,
                )
                pending_notes[note_key] += count
                continue
            finding_key = (email, service, rule.policy)
            record = pending_findings.setdefault(
                finding_key,
                {
                    "count": 0,
                    "condition": rule.condition,
                    "groups": groups,
                },
            )
            record["count"] = int(record["count"]) + count  # type: ignore[arg-type]
    _emit_actor_results(
        ctx.options.log_days, pending_notes, pending_findings, result
    )


def collect(ctx: context.Context) -> model.CollectorResult:
    """Inventories deny policies and `_Required` buckets."""
    result = model.CollectorResult(NAME)
    points = attachment_points(ctx)
    reads = context.fan_out(
        points, lambda point: _read_point(ctx, point), ctx.options.workers
    )
    summaries = []
    rules: list[DenyRule] = []
    for read in reads:
        read.merge_into(result)
        if read.data is not None:
            summary, point_rules = read.data
            summaries.append(summary)
            rules.extend(point_rules)
    bucket_reads = context.fan_out(
        _bucket_parents(ctx),
        lambda parent: _read_buckets(ctx, parent),
        ctx.options.workers,
    )
    buckets = []
    for read in bucket_reads:
        read.merge_into(result)
        if read.data is not None:
            buckets.append(read.data)
    result.data = {
        "attachment_points": summaries,
        "policy_count": sum(len(s["policies"]) for s in summaries),
        "log_buckets": buckets,
    }
    if ctx.options.log_days > 0:
        _actor_findings(ctx, buckets, rules, result)
    return result
