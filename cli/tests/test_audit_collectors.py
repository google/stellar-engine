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

"""Tests for the `stellar audit` collectors against the in-memory fake."""

import datetime

import pytest

import audit_fakes
from stellar_engine.audit import assured_workloads
from stellar_engine.audit import context
from stellar_engine.audit import iam_deny
from stellar_engine.audit import inventory
from stellar_engine.audit import model
from stellar_engine.audit import org_policy
from stellar_engine.audit import runner
from stellar_engine.audit import vpc_sc
from stellar_engine.gcp import api


def _options(**overrides):
    values = {"org_id": audit_fakes.ORG_ID, "workers": 1}
    values.update(overrides)
    return context.Options(**values)


def _ctx(fake, **overrides):
    ctx = context.Context(api=fake, options=_options(**overrides))
    hierarchy = context.walk(ctx)
    context.load_services(ctx, hierarchy)
    return ctx, hierarchy


def _rules(result):
    return sorted(f.rule for f in result.findings)


def test_walk_visits_every_folder_and_project():
    ctx, hierarchy = _ctx(audit_fakes.FakeAuditApi())
    assert [f.name for f in ctx.folders] == [
        audit_fakes.ORG,
        audit_fakes.TENANTS,
        audit_fakes.TENANT_A,
    ]
    assert [p.project_id for p in ctx.projects] == [
        audit_fakes.PLATFORM_PROJECT,
        audit_fakes.TENANT_PROJECT,
    ]
    assert ctx.projects[1].number == "3001"
    assert hierarchy.status is model.Status.OK


def test_walk_from_folder_roots_and_depth_limit():
    fake = audit_fakes.FakeAuditApi()
    ctx, hierarchy = _ctx(fake, folders=("100",), max_depth=0)
    assert [f.name for f in ctx.folders] == [audit_fakes.TENANTS]
    assert ctx.projects == []
    assert "--max-depth 0" in hierarchy.warnings[0]
    assert hierarchy.status is model.Status.WARNING
    assert ("get_folder", audit_fakes.TENANTS) in fake.calls


def test_walk_marks_and_adds_explicit_projects():
    fake = audit_fakes.FakeAuditApi()
    fake.state["extra_projects"] = {
        "outside-prj": audit_fakes._project("outside-prj", "4000", "folders/9")
    }
    ctx, _ = _ctx(
        fake,
        folders=("200",),
        projects=(audit_fakes.TENANT_PROJECT, "outside-prj"),
    )
    assert [(p.project_id, p.explicit) for p in ctx.projects] == [
        (audit_fakes.TENANT_PROJECT, True),
        ("outside-prj", True),
    ]


def test_walk_records_missing_explicit_project():
    _, hierarchy = _ctx(audit_fakes.FakeAuditApi(), projects=("missing-prj",))
    assert hierarchy.errors == ["projects.get projects/missing-prj: not found"]


def test_walk_records_list_errors():
    fake = audit_fakes.FakeAuditApi()
    fake.errors[("list_folders", audit_fakes.TENANTS)] = api.AccessDeniedError(
        "denied\ndetail"
    )
    _, hierarchy = _ctx(fake)
    assert hierarchy.errors == ["folders.list folders/100: denied"]
    assert hierarchy.status is model.Status.PARTIAL


@pytest.mark.parametrize(
    ("doc", "service", "expected"),
    [
        (None, "a", True),
        ({"spec": {"rules": [{"allowAll": True}]}}, "a", True),
        ({"spec": {"rules": [{"denyAll": True}]}}, "a", False),
        (
            {"spec": {"rules": [{"values": {"allowedValues": ["is:a"]}}]}},
            "a",
            True,
        ),
        (
            {"spec": {"rules": [{"values": {"allowedValues": ["b"]}}]}},
            "a",
            False,
        ),
        (
            {"spec": {"rules": [{"values": {"deniedValues": ["a"]}}]}},
            "a",
            False,
        ),
        (
            {
                "spec": {
                    "rules": [
                        {"condition": {"expression": "x"}, "allowAll": True}
                    ]
                }
            },
            "a",
            None,
        ),
    ],
)
def test_parse_policy_decides_values(doc, service, expected):
    assert org_policy.parse_policy(doc).allows(service) is expected


def test_parse_policy_boolean_enforce():
    policy = org_policy.parse_policy({"spec": {"rules": [{"enforce": True}]}})
    assert policy.to_dict()["enforce"] is True


def test_org_policy_flags_enabled_services_not_allowed():
    ctx, _ = _ctx(audit_fakes.FakeAuditApi())
    result = org_policy.collect(ctx)
    assert _rules(result) == [org_policy.RULE_DISALLOWED]
    finding = result.findings[0]
    assert finding.resource == f"projects/{audit_fakes.TENANT_PROJECT}"
    assert "bigquery.googleapis.com" in finding.message
    assert "iam.googleapis.com" not in finding.message
    entries = {e["resource"]: e for e in result.data["resources"]}
    assert entries[audit_fakes.TENANT_A]["sets_own_restrict_service_usage"]
    assert not entries[audit_fakes.TENANTS]["sets_own_restrict_service_usage"]
    assert entries[audit_fakes.TENANTS]["effective"]["gcp.resourceLocations"][
        "allowed_values"
    ] == ["in:us-locations"]


def test_org_policy_excludes_all_default_ungoverned_services():
    assert len(org_policy.DEFAULT_UNGOVERNED_SERVICES) == 13
    fake = audit_fakes.FakeAuditApi()
    fake.state["services"][audit_fakes.TENANT_PROJECT] = sorted(
        org_policy.DEFAULT_UNGOVERNED_SERVICES
    )
    ctx, _ = _ctx(fake)
    result = org_policy.collect(ctx)
    assert result.findings == []


def test_org_policy_ignore_service():
    ctx, _ = _ctx(
        audit_fakes.FakeAuditApi(),
        ignore_services=("bigquery.googleapis.com", "iam.googleapis.com"),
    )
    assert org_policy.collect(ctx).findings == []


def test_org_policy_skips_conditional_and_unknown_services():
    fake = audit_fakes.FakeAuditApi()
    key = (f"projects/{audit_fakes.TENANT_PROJECT}", audit_fakes.RSU)
    fake.state["effective"][key]["spec"]["rules"][0]["condition"] = {
        "expression": "resource.matchTag('a', 'b')"
    }
    fake.errors[("enabled_services", audit_fakes.PLATFORM_PROJECT)] = (
        api.CloudError("boom")
    )
    ctx, hierarchy = _ctx(fake)
    result = org_policy.collect(ctx)
    assert result.findings == []
    assert any("conditional" in note for note in result.notes)
    assert any("enabled services unknown" in note for note in result.notes)
    assert hierarchy.errors == ["services.list projects/platform-iac: boom"]


def test_org_policy_records_errors():
    fake = audit_fakes.FakeAuditApi()
    fake.errors[("effective_policy", audit_fakes.TENANTS)] = api.CloudError(
        "quota"
    )
    ctx, _ = _ctx(fake, constraints=(audit_fakes.RSU,))
    result = org_policy.collect(ctx)
    assert result.errors == ["policies.getEffectivePolicy folders/100: quota"]
    assert result.status is model.Status.PARTIAL


def test_assured_workloads_groups_violations_and_updates():
    ctx = context.Context(api=audit_fakes.FakeAuditApi(), options=_options())
    result = assured_workloads.collect(ctx)
    assert _rules(result) == [
        assured_workloads.RULE_UPDATE,
        assured_workloads.RULE_VIOLATION,
    ]
    violation = next(
        f for f in result.findings if f.rule == assured_workloads.RULE_VIOLATION
    )
    assert violation.severity is model.Severity.HIGH
    assert "2 unresolved ORG_POLICY violations" in violation.message
    assert "(1 unacknowledged)" in violation.message
    update = next(
        f for f in result.findings if f.rule == assured_workloads.RULE_UPDATE
    )
    assert "constraints/gcp.restrictServiceUsage on folders/100" in (
        update.message
    )
    workload = result.data["workloads"][0]
    assert workload["compliance_regime"] == "IL5"
    assert workload["violation_counts"] == {"RESOLVED": 1, "UNRESOLVED": 2}
    assert workload["kms_settings"] is True
    assert workload["resources"][0]["resource_id"] == "100"


def test_assured_workloads_acknowledged_only_is_medium():
    fake = audit_fakes.FakeAuditApi()
    for violation in fake.state["violations"][audit_fakes.WORKLOAD]:
        violation["acknowledged"] = True
    ctx = context.Context(api=fake, options=_options())
    result = assured_workloads.collect(ctx)
    severities = {
        f.severity
        for f in result.findings
        if f.rule == assured_workloads.RULE_VIOLATION
    }
    assert severities == {model.Severity.MEDIUM}


def test_assured_workloads_notes_empty_location_and_limit():
    fake = audit_fakes.FakeAuditApi()
    ctx = context.Context(
        api=fake, options=_options(aw_locations=("us-east4",))
    )
    result = assured_workloads.collect(ctx)
    assert result.data == {"workloads": []}
    assert "--aw-location" in result.notes[0]
    ctx = context.Context(api=fake, options=_options(violation_limit=2))
    result = assured_workloads.collect(ctx)
    assert result.status is model.Status.WARNING
    assert any("--violation-limit" in warning for warning in result.warnings)


def test_assured_workloads_errors():
    fake = audit_fakes.FakeAuditApi()
    fake.errors["list_violations"] = api.AccessDeniedError("no violations")
    fake.errors[("list_workloads", "eu")] = api.ApiDisabledError(
        "assuredworkloads.googleapis.com", "42"
    )
    ctx = context.Context(api=fake, options=_options(aw_locations=("us", "eu")))
    result = assured_workloads.collect(ctx)
    assert result.errors == [
        f"violations.list {audit_fakes.WORKLOAD}: no violations"
    ]
    assert any(
        "assuredworkloads.googleapis.com" in warning
        or "Assured Workloads API is disabled" in warning
        for warning in result.warnings
    )
    assert _rules(result) == [assured_workloads.RULE_UPDATE]


def test_assured_workloads_api_disabled_degrades_to_warning():
    fake = audit_fakes.FakeAuditApi().clean()
    fake.errors["list_workloads"] = api.ApiDisabledError(
        "assuredworkloads.googleapis.com", "42"
    )
    ctx = context.Context(api=fake, options=_options(aw_locations=("us",)))
    result = assured_workloads.collect(ctx)
    assert result.status is model.Status.WARNING
    assert result.errors == []
    assert len(result.warnings) == 1
    assert "42" in result.warnings[0]


def test_iam_deny_summarizes_policies_and_buckets():
    fake = audit_fakes.FakeAuditApi()
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,))
    result = iam_deny.collect(ctx)
    points = [p["attachment_point"] for p in result.data["attachment_points"]]
    assert points == [
        audit_fakes.ORG,
        audit_fakes.TENANTS,
        audit_fakes.TENANT_A,
        f"projects/{audit_fakes.PLATFORM_PROJECT}",
    ]
    assert result.data["policy_count"] == 2
    org_rule = result.data["attachment_points"][0]["policies"][0]["rules"][0]
    assert org_rule["services"] == ["logging.googleapis.com"]
    assert org_rule["condition"] == "resource.matchTag('x', 'y')"
    assert _rules(result) == [iam_deny.RULE_NO_EXCEPTIONS]
    assert result.data["log_buckets"] == [
        {
            "parent": audit_fakes.ORG,
            "required_location": "global",
            "default_location": "global",
        },
        {
            "parent": f"projects/{audit_fakes.PLATFORM_PROJECT}",
            "required_location": "us-east4",
            "default_location": "us-east4",
        },
    ]
    assert "admin_activity" not in result.data
    assert not any(call[0] == "list_log_entries" for call in fake.calls)


def test_iam_deny_missing_required_bucket():
    fake = audit_fakes.FakeAuditApi()
    fake.state["buckets"][audit_fakes.ORG] = []
    ctx, _ = _ctx(fake)
    result = iam_deny.collect(ctx)
    assert iam_deny.RULE_REQUIRED_BUCKET in _rules(result)


def test_iam_deny_actor_impact_from_required_bucket():
    fake = audit_fakes.FakeAuditApi()
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=7)
    result = iam_deny.collect(ctx)
    actors = [f for f in result.findings if f.rule == iam_deny.RULE_ACTOR]
    assert actors == []
    assert any(
        "bob@example.com" in note
        and "principalSet://goog/group/admins@example.com" in note
        and "resource.matchTag('x', 'y')" in note
        for note in result.notes
    )
    view = (
        f"projects/{audit_fakes.PLATFORM_PROJECT}/locations/us-east4/"
        "buckets/_Required/views/_AllLogs"
    )
    assert ("list_log_entries", (view,)) in fake.calls
    assert result.data["admin_activity"]["entries"] == 4


def test_iam_deny_unexcepted_actor_without_group_and_case_insensitive():
    fake = audit_fakes.FakeAuditApi()
    fake.state["deny"][audit_fakes.DENY_ORG]["rules"][0]["denyRule"][
        "exceptionPrincipals"
    ] = ["principal://goog/subject/alice@example.com"]
    fake.state["activity"] = [
        audit_fakes._entry("Alice@Example.com", "logging.googleapis.com"),
        audit_fakes._entry("bob@example.com", "logging.googleapis.com"),
    ]
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=7)
    result = iam_deny.collect(ctx)
    actors = [f for f in result.findings if f.rule == iam_deny.RULE_ACTOR]
    assert len(actors) == 1
    assert actors[0].severity is model.Severity.MEDIUM
    assert actors[0].message.startswith("bob@example.com made 1 logging")
    assert "resource.matchTag('x', 'y')" in actors[0].message


def test_iam_deny_service_agent_and_deleted_exceptions():
    fake = audit_fakes.FakeAuditApi()
    fake.state["deny"][audit_fakes.DENY_ORG]["rules"][0]["denyRule"] = {
        "deniedPrincipals": ["principalSet://goog/public:all"],
        "exceptionPrincipals": [
            (
                "principalSet://cloudresourcemanager.googleapis.com/"
                "projects/3000/type/ServiceAgent"
            ),
            "deleted:principal://goog/subject/bob@example.com?uid=123",
            "deleted:principalSet://goog/group/admins@example.com?uid=456",
        ],
        "deniedPermissions": [
            "logging.googleapis.com/sinks.delete",
            "pubsub.googleapis.com/topics.delete",
        ],
    }
    fake.state["activity"] = [
        audit_fakes._entry(
            "service-3000@gcp-sa-logging.iam.gserviceaccount.com",
            "logging.googleapis.com",
        ),
        audit_fakes._entry(
            "3000@cloudservices.gserviceaccount.com",
            "logging.googleapis.com",
        ),
        audit_fakes._entry(
            "service-3001@gcp-sa-logging.iam.gserviceaccount.com",
            "logging.googleapis.com",
        ),
        audit_fakes._entry(
            "deployer@platform-iac.iam.gserviceaccount.com",
            "pubsub.googleapis.com",
        ),
        audit_fakes._entry("bob@example.com", "logging.googleapis.com"),
    ]
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=7)
    result = iam_deny.collect(ctx)
    flagged = {
        f.message.split(" made ")[0]
        for f in result.findings
        if f.rule == iam_deny.RULE_ACTOR
    }
    assert flagged == {
        "service-3001@gcp-sa-logging.iam.gserviceaccount.com",
        "deployer@platform-iac.iam.gserviceaccount.com",
        "bob@example.com",
    }

    deleted_only = iam_deny.DenyRule(
        policy="p",
        denied_principals=("principalSet://goog/public:all",),
        exception_principals=(
            "deleted:principal://goog/subject/bob@example.com?uid=123",
        ),
        denied_permissions=("logging.googleapis.com/sinks.delete",),
        condition="",
    )
    assert not deleted_only.excepts("bob@example.com")


def test_iam_deny_folder_scope_and_no_cross_rule_exemption():
    fake = audit_fakes.FakeAuditApi()
    fake.state["deny"][audit_fakes.DENY_ORG]["rules"][0]["denyRule"][
        "exceptionPrincipals"
    ] = []
    fake.state["deny"][audit_fakes.DENY_FOLDER]["rules"][0]["denyRule"] = {
        "deniedPrincipals": ["principalSet://goog/public:all"],
        "exceptionPrincipals": [
            "principal://goog/subject/alice@example.com",
            (
                "principalSet://cloudresourcemanager.googleapis.com/"
                "folders/100/type/ServiceAgent"
            ),
        ],
        "deniedPermissions": [
            "logging.googleapis.com/sinks.delete",
            "secretmanager.googleapis.com/secrets.delete",
        ],
    }
    fake.state["buckets"][f"projects/{audit_fakes.TENANT_PROJECT}"] = [
        {
            "name": f"projects/{audit_fakes.TENANT_PROJECT}/locations/"
            "global/buckets/_Required"
        }
    ]
    fake.state["activity"] = [
        {
            "logName": f"projects/{audit_fakes.PLATFORM_PROJECT}/logs/"
            "cloudaudit.googleapis.com%2Factivity",
            "protoPayload": {
                "serviceName": "secretmanager.googleapis.com",
                "authenticationInfo": {"principalEmail": "carol@example.com"},
            },
        },
        {
            "logName": f"projects/{audit_fakes.TENANT_PROJECT}/logs/"
            "cloudaudit.googleapis.com%2Factivity",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "authenticationInfo": {"principalEmail": "alice@example.com"},
            },
        },
        {
            "logName": f"projects/{audit_fakes.TENANT_PROJECT}/logs/"
            "cloudaudit.googleapis.com%2Factivity",
            "protoPayload": {
                "serviceName": "secretmanager.googleapis.com",
                "authenticationInfo": {
                    "principalEmail": (
                        "service-3001@gcp-sa-secretmanager.iam."
                        "gserviceaccount.com"
                    )
                },
            },
        },
    ]
    ctx, _ = _ctx(
        fake,
        projects=(audit_fakes.PLATFORM_PROJECT, audit_fakes.TENANT_PROJECT),
        log_days=7,
    )
    result = iam_deny.collect(ctx)
    actors = [f for f in result.findings if f.rule == iam_deny.RULE_ACTOR]
    # carol@example.com on platform-iac is NOT flagged by folders/100 rule;
    # service-3001 is excepted by folders/100 ServiceAgent;
    # alice@example.com is excepted on folders/100 but flagged on DENY_ORG.
    assert len(actors) == 1
    assert actors[0].resource == audit_fakes.DENY_ORG
    assert "alice@example.com" in actors[0].message


def test_iam_deny_logs_need_explicit_projects():
    ctx, _ = _ctx(audit_fakes.FakeAuditApi(), log_days=7)
    result = iam_deny.collect(ctx)
    assert any("No --project" in note for note in result.notes)


def test_view_names_fall_back_to_project():
    buckets = [{"parent": "projects/p", "required_location": ""}]
    assert iam_deny.view_names(buckets, iam_deny.REQUIRED_BUCKET) == [
        "projects/p"
    ]


def test_iam_deny_errors():
    fake = audit_fakes.FakeAuditApi()
    fake.errors[("get_deny_policy", audit_fakes.DENY_ORG)] = api.CloudError(
        "gone"
    )
    fake.errors["list_log_entries"] = api.AccessDeniedError("logs")
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=1)
    result = iam_deny.collect(ctx)
    assert f"policies.get {audit_fakes.DENY_ORG}: gone" in result.errors
    assert any(e.startswith("entries.list ") for e in result.errors)


def test_vpc_sc_wildcards_dry_run_and_outside_projects():
    ctx, _ = _ctx(audit_fakes.FakeAuditApi())
    result = vpc_sc.collect(ctx)
    by_rule = {f.rule: f for f in result.findings}
    assert set(by_rule) == {
        vpc_sc.RULE_WILDCARD,
        vpc_sc.RULE_DRY_RUN,
        vpc_sc.RULE_OUTSIDE_PERIMETER,
    }
    wildcard = by_rule[vpc_sc.RULE_WILDCARD]
    assert wildcard.severity is model.Severity.HIGH
    assert "any identity, any source, any resource" in wildcard.message
    outside = by_rule[vpc_sc.RULE_OUTSIDE_PERIMETER]
    assert outside.severity is model.Severity.MEDIUM
    assert audit_fakes.PLATFORM_PROJECT in outside.message
    perimeter = result.data["access_policies"][0]["perimeters"][0]
    assert perimeter["dry_run_diff"] == {
        "restricted_services": {
            "added": ["bigquery.googleapis.com"],
            "removed": [],
        },
        "ingress_policies": {
            "enforced": 1,
            "dry_run": 0,
            "added": [],
            "removed": [
                {
                    "ingressFrom": {
                        "identityType": "ANY_IDENTITY",
                        "sources": [{"accessLevel": "*"}],
                    },
                    "ingressTo": {
                        "operations": [{"serviceName": audit_fakes.STORAGE}],
                        "resources": ["*"],
                    },
                }
            ],
        },
    }
    assert result.data["projects_outside_enforced_perimeters"] == [
        audit_fakes.PLATFORM_PROJECT
    ]


def test_vpc_sc_same_count_rule_edit_and_vpc_accessible_services_diff():
    fake = audit_fakes.FakeAuditApi()
    perimeter = fake.state["perimeters"]["accessPolicies/9"][0]
    perimeter["status"] = {
        "resources": ["projects/3001"],
        "restrictedServices": ["storage.googleapis.com"],
        "vpcAccessibleServices": {
            "enableRestriction": True,
            "allowedServices": ["storage.googleapis.com"],
        },
        "ingressPolicies": [
            {
                "ingressFrom": {"identities": ["user:a@example.com"]},
                "ingressTo": {"resources": ["projects/3001"]},
            }
        ],
        "egressPolicies": [
            {
                "egressFrom": {"identities": ["user:a@example.com"]},
                "egressTo": {"resources": ["projects/9999"]},
            }
        ],
    }
    perimeter["spec"] = {
        "resources": ["projects/3001"],
        "restrictedServices": ["storage.googleapis.com"],
        "vpcAccessibleServices": {
            "enableRestriction": True,
            "allowedServices": [
                "bigquery.googleapis.com",
                "storage.googleapis.com",
            ],
        },
        "ingressPolicies": [
            {
                "ingressFrom": {"identities": ["user:b@example.com"]},
                "ingressTo": {"resources": ["projects/3001"]},
            }
        ],
        "egressPolicies": [
            {
                "egressFrom": {"identities": ["user:c@example.com"]},
                "egressTo": {"resources": ["projects/9999"]},
            }
        ],
    }
    ctx, _ = _ctx(fake)
    result = vpc_sc.collect(ctx)
    diff = result.data["access_policies"][0]["perimeters"][0]["dry_run_diff"]
    assert set(diff) == {
        "ingress_policies",
        "egress_policies",
        "vpc_accessible_services",
    }
    assert diff["ingress_policies"]["enforced"] == 1
    assert diff["ingress_policies"]["dry_run"] == 1
    assert diff["egress_policies"]["enforced"] == 1
    assert diff["egress_policies"]["dry_run"] == 1
    assert diff["vpc_accessible_services"]["dry_run"]["allowed_services"] == [
        "bigquery.googleapis.com",
        "storage.googleapis.com",
    ]
    assert vpc_sc.RULE_DRY_RUN in _rules(result)

    # Reordered nested lists should not produce dry-run diff.
    perimeter["status"] = {
        "resources": ["projects/3001"],
        "restrictedServices": ["storage.googleapis.com"],
        "ingressPolicies": [
            {
                "ingressFrom": {
                    "identities": ["user:b@example.com", "user:a@example.com"]
                },
                "ingressTo": {"resources": ["projects/3001"]},
            }
        ],
    }
    perimeter["spec"] = {
        "resources": ["projects/3001"],
        "restrictedServices": ["storage.googleapis.com"],
        "ingressPolicies": [
            {
                "ingressFrom": {
                    "identities": ["user:a@example.com", "user:b@example.com"]
                },
                "ingressTo": {"resources": ["projects/3001"]},
            }
        ],
    }
    reordered = vpc_sc.collect(ctx)
    assert (
        reordered.data["access_policies"][0]["perimeters"][0]["dry_run_diff"]
        == {}
    )
    assert vpc_sc.RULE_DRY_RUN not in _rules(reordered)


def test_vpc_sc_bridge_not_protected_and_api_disabled_warns():
    fake = audit_fakes.FakeAuditApi().clean()
    perimeter = fake.state["perimeters"]["accessPolicies/9"][0]
    perimeter["perimeterType"] = "PERIMETER_TYPE_BRIDGE"
    perimeter["status"] = {
        "resources": ["projects/3000", "projects/3001"],
    }
    ctx, _ = _ctx(fake)
    result = vpc_sc.collect(ctx)
    assert sorted(result.data["projects_outside_enforced_perimeters"]) == [
        audit_fakes.PLATFORM_PROJECT,
        audit_fakes.TENANT_PROJECT,
    ]

    disabled = audit_fakes.FakeAuditApi().clean()
    disabled.errors["list_access_policies"] = api.ApiDisabledError(
        "accesscontextmanager.googleapis.com", "42"
    )
    disabled_result = vpc_sc.collect(
        context.Context(api=disabled, options=_options())
    )
    assert disabled_result.status is model.Status.WARNING
    assert disabled_result.errors == []
    assert len(disabled_result.warnings) == 1


def test_vpc_sc_dry_run_wildcard_is_low_and_bridge_skips_services():
    fake = audit_fakes.FakeAuditApi()
    perimeter = fake.state["perimeters"]["accessPolicies/9"][0]
    perimeter["spec"]["egressPolicies"] = [
        {"egressTo": {"operations": [{"serviceName": "*"}]}}
    ]
    perimeter["status"]["ingressPolicies"] = []
    perimeter["status"]["restrictedServices"] = []
    ctx, _ = _ctx(fake)
    result = vpc_sc.collect(ctx)
    wildcard = next(
        f for f in result.findings if f.rule == vpc_sc.RULE_WILDCARD
    )
    assert wildcard.severity is model.Severity.LOW
    assert "dry-run egress rule 1 allows any service" in wildcard.message
    assert vpc_sc.RULE_NO_SERVICES in _rules(result)
    perimeter["perimeterType"] = "PERIMETER_TYPE_BRIDGE"
    assert vpc_sc.RULE_NO_SERVICES not in _rules(vpc_sc.collect(ctx))


def test_vpc_sc_violations_from_default_bucket():
    fake = audit_fakes.FakeAuditApi()
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=3)
    result = vpc_sc.collect(ctx)
    rules = _rules(result)
    assert vpc_sc.RULE_VIOLATIONS in rules
    assert vpc_sc.RULE_DRY_RUN_VIOLATIONS in rules
    groups = result.data["violations"]["groups"]
    assert [(g["dry_run"], g["count"]) for g in groups] == [
        (False, 1),
        (True, 2),
    ]
    view = (
        f"projects/{audit_fakes.PLATFORM_PROJECT}/locations/us-east4/"
        "buckets/_Default/views/_Default"
    )
    assert ("list_log_entries", (view,)) in fake.calls


def test_vpc_sc_access_policy_error_is_error_status():
    fake = audit_fakes.FakeAuditApi()
    fake.errors["list_access_policies"] = api.AccessDeniedError("acm")
    ctx = context.Context(api=fake, options=_options())
    result = vpc_sc.collect(ctx)
    assert result.status is model.Status.ERROR


def test_vpc_sc_missing_default_bucket_records_warning():
    fake = audit_fakes.FakeAuditApi()
    fake.state["buckets"][f"projects/{audit_fakes.PLATFORM_PROJECT}"] = [
        {
            "name": (
                f"projects/{audit_fakes.PLATFORM_PROJECT}/locations/"
                "us-east4/buckets/_Required"
            )
        }
    ]
    ctx, _ = _ctx(fake, projects=(audit_fakes.PLATFORM_PROJECT,), log_days=3)
    result = vpc_sc.collect(ctx)
    assert result.status is model.Status.WARNING
    assert any("_Default" in warning for warning in result.warnings)


def test_log_and_violation_truncation_warn_for_strict():
    fake = audit_fakes.FakeAuditApi()
    options = _options(
        projects=(audit_fakes.PLATFORM_PROJECT,),
        log_days=7,
        log_limit=2,
        violation_limit=2,
    )
    report = runner.run(
        fake,
        options,
        [assured_workloads.NAME, iam_deny.NAME, vpc_sc.NAME],
        now=_fixed,
    )
    by_name = {result.name: result for result in report.results}
    aw_result = by_name[assured_workloads.NAME]
    assert aw_result.status is model.Status.WARNING
    assert any("--violation-limit" in w for w in aw_result.warnings)
    assert by_name[iam_deny.NAME].status is model.Status.WARNING
    assert any("--log-limit" in w for w in by_name[iam_deny.NAME].warnings)
    assert by_name[vpc_sc.NAME].status is model.Status.WARNING
    assert any("--log-limit" in w for w in by_name[vpc_sc.NAME].warnings)
    assert report.exit_code(strict=False) == model.EXIT_FINDINGS
    assert report.exit_code(strict=True) == model.EXIT_ERRORS


def test_inventory_reads_enabled_services_only():
    fake = audit_fakes.FakeAuditApi()
    ctx, _ = _ctx(fake)
    result = inventory.collect(ctx)
    assert _rules(result) == [
        inventory.RULE_DEFAULT_SA,
        inventory.RULE_NO_CONDITION,
    ]
    tenant = next(
        p
        for p in result.data["projects"]
        if p["project_id"] == audit_fakes.TENANT_PROJECT
    )
    assert [t["id"] for t in tenant["build_triggers"]] == ["t1", "t2"]
    assert [p["name"] for p in tenant["wif_pools"]] == [audit_fakes.POOL]
    github = tenant["wif_pools"][0]["providers"][0]
    assert github["issuer_uri"] == "https://token.actions.githubusercontent.com"
    assert github["kind"] == "oidc"
    assert tenant["fleet_memberships"][0]["state"] == "READY"
    platform = next(
        p
        for p in result.data["projects"]
        if p["project_id"] == audit_fakes.PLATFORM_PROJECT
    )
    assert "wif_pools" not in platform
    assert ("list_wif_pools", audit_fakes.PLATFORM_PROJECT) not in fake.calls


def test_inventory_disabled_provider_and_errors():
    fake = audit_fakes.FakeAuditApi()
    fake.state["providers"][audit_fakes.POOL][0]["disabled"] = True
    fake.errors[("list_memberships", audit_fakes.TENANT_PROJECT)] = (
        api.CloudError("hub")
    )
    ctx, _ = _ctx(fake)
    result = inventory.collect(ctx)
    assert inventory.RULE_NO_CONDITION not in _rules(result)
    assert result.errors == ["memberships.list projects/tenant-a-prj: hub"]


def test_inventory_skips_deleted_wif_pools_and_reads_trigger_sources():
    fake = audit_fakes.FakeAuditApi()
    deleted_pool = (
        "projects/3001/locations/global/workloadIdentityPools/old-pool"
    )
    fake.state["pools"][audit_fakes.TENANT_PROJECT].append(
        {"name": deleted_pool, "state": "DELETED"}
    )
    fake.state["providers"][deleted_pool] = [
        {"name": f"{deleted_pool}/providers/uncond", "state": "ACTIVE"}
    ]
    fake.state["triggers"][(audit_fakes.TENANT_PROJECT, "us-east4")] = [
        {
            "id": "t-csr",
            "name": "csr-build",
            "triggerTemplate": {"projectId": "src-prj", "repoName": "app"},
            "gitFileSource": {"path": "ci/cloudbuild.yaml"},
        },
        {
            "id": "t-manual",
            "name": "manual-build",
            "sourceToBuild": {"uri": "https://gitlab.example.com/org/repo"},
        },
    ]
    ctx, _ = _ctx(fake)
    result = inventory.collect(ctx)
    assert ("list_wif_providers", deleted_pool) not in fake.calls
    tenant = next(
        p
        for p in result.data["projects"]
        if p["project_id"] == audit_fakes.TENANT_PROJECT
    )
    assert [p["name"] for p in tenant["wif_pools"]] == [audit_fakes.POOL]
    by_id = {t["id"]: t for t in tenant["build_triggers"]}
    assert by_id["t-csr"]["repository"] == "src-prj/app"
    assert by_id["t-csr"]["filename"] == "ci/cloudbuild.yaml"
    assert (
        by_id["t-manual"]["repository"] == "https://gitlab.example.com/org/repo"
    )
    assert any("global, us-east4" in note for note in result.notes)


def test_runner_selects_collectors_and_exit_codes():
    fake = audit_fakes.FakeAuditApi()
    report = runner.run(fake, _options(), [assured_workloads.NAME], now=_fixed)
    assert [r.name for r in report.results] == [assured_workloads.NAME]
    assert report.exit_code() == model.EXIT_FINDINGS
    assert not any(call[0] == "list_folders" for call in fake.calls)
    clean = runner.run(audit_fakes.FakeAuditApi().clean(), _options(), [])
    assert clean.exit_code() == model.EXIT_CLEAN, clean.findings
    broken = audit_fakes.FakeAuditApi().clean()
    broken.errors["list_perimeters"] = api.CloudError("x")
    assert runner.run(broken, _options(), []).exit_code() == model.EXIT_ERRORS


def test_runner_parallel_matches_serial():
    serial = runner.run(audit_fakes.FakeAuditApi(), _options(), [], _fixed)
    parallel = runner.run(
        audit_fakes.FakeAuditApi(), _options(workers=8), [], _fixed
    )
    assert serial.to_dict() == parallel.to_dict()


def _fixed():
    return datetime.datetime(2026, 12, 1, tzinfo=datetime.UTC)


def test_assured_workloads_null_name_and_exception_violations():
    fake = audit_fakes.FakeAuditApi()
    fake.state["workloads"]["us"].append({"name": None, "displayName": None})
    fake.state["violations"][audit_fakes.WORKLOAD].append(
        {
            "name": f"{audit_fakes.WORKLOAD}/violations/v4",
            "state": "EXCEPTION",
            "category": "ORG_POLICY",
            "nonCompliantOrgPolicy": (
                f"{audit_fakes.TENANT_A}/policies/{audit_fakes.RSU}"
            ),
        }
    )
    ctx = context.Context(api=fake, options=_options(aw_locations=("us",)))
    result = assured_workloads.collect(ctx)
    excepted = [
        f
        for f in result.findings
        if f.rule == assured_workloads.RULE_VIOLATION_EXCEPTION
    ]
    assert len(excepted) == 1
    assert excepted[0].severity is model.Severity.LOW
    assert "state EXCEPTION" in excepted[0].message
    assert any(w["name"] == "" for w in result.data["workloads"])


def test_iam_deny_service_agent_unknown_container_fails_closed():
    rule = iam_deny.DenyRule(
        policy="p",
        denied_principals=("principalSet://goog/public:all",),
        exception_principals=(
            "principalSet://cloudresourcemanager.googleapis.com/"
            "organizations/123456789012/type/ServiceAgent",
        ),
        denied_permissions=("logging.googleapis.com/sinks.delete",),
        condition="",
    )
    # External project 9999 is absent from project_ancestors -> fail closed.
    assert not rule.excepts(
        "service-9999@gcp-sa-logging.iam.gserviceaccount.com",
        project_ancestors={"projects/3001": {"organizations/123456789012"}},
    )
    # Known project 3001 under org 123456789012 -> matches.
    assert rule.excepts(
        "service-3001@gcp-sa-logging.iam.gserviceaccount.com",
        project_ancestors={"projects/3001": {"organizations/123456789012"}},
    )
    # Unknown/unscoped container -> fail closed.
    assert not rule.excepts(
        "service-3001@gcp-sa-logging.iam.gserviceaccount.com",
        project_ancestors=None,
    )


def test_iam_deny_checks_denied_principals_method_sa_and_aggregates():
    fake = audit_fakes.FakeAuditApi()
    fake.state["deny"][audit_fakes.DENY_ORG]["rules"] = [
        {
            "denyRule": {
                "deniedPrincipals": [
                    "principal://goog/subject/mallory@example.com",
                    "principal://iam.googleapis.com/projects/-/serviceAccounts/"
                    "ci@platform-iac.iam.gserviceaccount.com",
                ],
                "exceptionPrincipals": [
                    "principalSet://goog/group/admins@example.com",
                ],
                "deniedPermissions": ["logging.googleapis.com/sinks.delete"],
            }
        }
    ]
    fake.state["buckets"][f"projects/{audit_fakes.TENANT_PROJECT}"] = [
        {
            "name": (
                f"projects/{audit_fakes.TENANT_PROJECT}/locations/global/"
                "buckets/_Required"
            )
        }
    ]
    fake.state["activity"] = [
        # Non-targeted principal -> ignored.
        {
            "logName": f"projects/{audit_fakes.PLATFORM_PROJECT}/logs/a",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "methodName": "google.logging.v2.ConfigServiceV2.DeleteSink",
                "authenticationInfo": {"principalEmail": "other@example.com"},
            },
        },
        # Targeted principal, routine non-denied method -> ignored.
        {
            "logName": f"projects/{audit_fakes.PLATFORM_PROJECT}/logs/a",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "methodName": "google.logging.v2.ConfigServiceV2.CreateSink",
                "authenticationInfo": {
                    "principalEmail": "ci@platform-iac.iam.gserviceaccount.com"
                },
            },
        },
        # Unexcepted service account on two projects -> Finding (not note)
        # with aggregated count = 3.
        {
            "logName": f"projects/{audit_fakes.PLATFORM_PROJECT}/logs/a",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "methodName": "google.logging.v2.ConfigServiceV2.DeleteSink",
                "authenticationInfo": {
                    "principalEmail": "ci@platform-iac.iam.gserviceaccount.com"
                },
            },
        },
        {
            "logName": f"projects/{audit_fakes.TENANT_PROJECT}/logs/a",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "methodName": "google.logging.v2.ConfigServiceV2.DeleteSink",
                "authenticationInfo": {
                    "principalEmail": "ci@platform-iac.iam.gserviceaccount.com"
                },
            },
        },
        {
            "logName": f"projects/{audit_fakes.TENANT_PROJECT}/logs/a",
            "protoPayload": {
                "serviceName": "logging.googleapis.com",
                "methodName": "google.logging.v2.ConfigServiceV2.DeleteSink",
                "authenticationInfo": {
                    "principalEmail": "ci@platform-iac.iam.gserviceaccount.com"
                },
            },
        },
    ]
    ctx, _ = _ctx(
        fake,
        projects=(audit_fakes.PLATFORM_PROJECT, audit_fakes.TENANT_PROJECT),
        log_days=7,
    )
    result = iam_deny.collect(ctx)
    actors = [f for f in result.findings if f.rule == iam_deny.RULE_ACTOR]
    assert len(actors) == 1
    assert "ci@platform-iac.iam.gserviceaccount.com made 3 logging" in (
        actors[0].message
    )
    assert "principalSet://goog/group/admins@example.com" in actors[0].message


def test_vpc_sc_wildcards_canonical_and_empty_access_policies():
    fake = audit_fakes.FakeAuditApi().clean()
    perimeter = fake.state["perimeters"]["accessPolicies/9"][0]
    perimeter["useExplicitDryRunSpec"] = True
    perimeter["status"]["egressPolicies"] = [
        {
            "egressFrom": {
                "identityType": "ANY_IDENTITY",
                "sources": [{"resource": "*"}],
            },
            "egressTo": {"externalResources": ["*"]},
        },
        {
            "egressFrom": {"identityType": "ANY_USER_ACCOUNT"},
            "egressTo": {"resources": ["projects/9999"]},
        },
        {
            "egressFrom": {"identityType": "ANY_SERVICE_ACCOUNT"},
            "egressTo": {"resources": ["projects/9999"]},
        },
    ]
    # Nested empty dict/list should canonicalize equal to {}.
    perimeter["status"]["ingressPolicies"] = [{"egressFrom": {"sources": []}}]
    perimeter["spec"] = {
        **perimeter["status"],
        "ingressPolicies": [{}],
    }
    ctx, _ = _ctx(fake)
    result = vpc_sc.collect(ctx)
    wildcards = [f for f in result.findings if f.rule == vpc_sc.RULE_WILDCARD]
    enforced_egress = [
        f for f in wildcards if "enforced egress rule" in f.message
    ]
    assert enforced_egress[0].severity is model.Severity.HIGH
    assert "any source" in enforced_egress[0].message
    assert "any external resource" in enforced_egress[0].message
    assert "any user account" in enforced_egress[1].message
    assert "any service account" in enforced_egress[2].message
    assert vpc_sc.RULE_DRY_RUN not in _rules(result)

    # Empty access policies still emit RULE_OUTSIDE_PERIMETER finding.
    empty_acm = audit_fakes.FakeAuditApi().clean()
    empty_acm.state["access_policies"] = []
    ctx_empty, _ = _ctx(empty_acm)
    empty_result = vpc_sc.collect(ctx_empty)
    assert vpc_sc.RULE_OUTSIDE_PERIMETER in _rules(empty_result)
    assert sorted(
        empty_result.data["projects_outside_enforced_perimeters"]
    ) == [audit_fakes.PLATFORM_PROJECT, audit_fakes.TENANT_PROJECT]


def test_total_failure_reports_error_status_not_partial():
    # Hierarchy 100% failure (org root).
    broken_org = audit_fakes.FakeAuditApi()
    broken_org.errors["list_folders"] = api.AccessDeniedError("no folders")
    broken_org.errors["list_projects"] = api.AccessDeniedError("no projects")
    _, hierarchy = _ctx(broken_org)
    assert hierarchy.status is model.Status.ERROR

    # Hierarchy 100% failure (explicit folder root).
    broken_folder = audit_fakes.FakeAuditApi()
    broken_folder.errors["get_folder"] = api.AccessDeniedError("no folder")
    _, folder_hierarchy = _ctx(broken_folder, folders=("100",))
    assert folder_hierarchy.status is model.Status.ERROR

    # Org policy 100% failure.
    broken_op = audit_fakes.FakeAuditApi()
    broken_op.errors["effective_policy"] = api.AccessDeniedError("no op")
    broken_op.errors["own_policy"] = api.AccessDeniedError("no own op")
    ctx_op, _ = _ctx(broken_op)
    op_result = org_policy.collect(ctx_op)
    assert op_result.status is model.Status.ERROR
    assert op_result.data == {"resources": []}
