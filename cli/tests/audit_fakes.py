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

"""In-memory `AuditApi` fake with a small sample organization.

The sample has one tenant folder tree, one platform project, one Assured
Workloads workload, deny policies, a perimeter, and inventory, so each
collector has something to find. Tests change one field to model one
condition; a value in `errors` keyed by method name, or by method name and
first argument, makes that call raise.
"""

import copy
import dataclasses
from typing import Any

from stellar_engine.audit import context

ORG_ID = "123456789012"
ORG = f"organizations/{ORG_ID}"
TENANTS = "folders/100"
TENANT_A = "folders/200"
TENANT_PROJECT = "tenant-a-prj"
PLATFORM_PROJECT = "platform-iac"
WORKLOAD = f"{ORG}/locations/us/workloads/wl-1"
DENY_ORG = (
    "policies/cloudresourcemanager.googleapis.com%2Forganizations%2F"
    f"{ORG_ID}/denypolicies/platform-logging"
)
DENY_FOLDER = (
    "policies/cloudresourcemanager.googleapis.com%2Ffolders%2F100"
    "/denypolicies/block-all"
)
POOL = "projects/3001/locations/global/workloadIdentityPools/ci"
RSU = context.SERVICE_RSU
STORAGE = "storage.googleapis.com"


def _project(project_id, number, parent):
    return {
        "name": f"projects/{number}",
        "projectId": project_id,
        "parent": parent,
        "state": "ACTIVE",
    }


def _sample() -> dict[str, Any]:
    return {
        "folders": {
            ORG: [{"name": TENANTS, "displayName": "tenants"}],
            TENANTS: [{"name": TENANT_A, "displayName": "tenant-a"}],
            TENANT_A: [],
        },
        "projects": {
            ORG: [_project(PLATFORM_PROJECT, "3000", ORG)],
            TENANTS: [],
            TENANT_A: [_project(TENANT_PROJECT, "3001", TENANT_A)],
        },
        "services": {
            TENANT_PROJECT: [
                "bigquery.googleapis.com",
                "cloudbuild.googleapis.com",
                "compute.googleapis.com",
                "gkehub.googleapis.com",
                "iam.googleapis.com",
                "storage.googleapis.com",
            ],
            PLATFORM_PROJECT: [
                "cloudbuild.googleapis.com",
                "logging.googleapis.com",
            ],
        },
        "effective": {
            (f"projects/{TENANT_PROJECT}", RSU): {
                "spec": {
                    "rules": [
                        {
                            "values": {
                                "allowedValues": [
                                    "compute.googleapis.com",
                                    "is:storage.googleapis.com",
                                    "cloudbuild.googleapis.com",
                                    "gkehub.googleapis.com",
                                ]
                            }
                        }
                    ]
                }
            },
            (TENANTS, "gcp.resourceLocations"): {
                "spec": {
                    "rules": [
                        {"values": {"allowedValues": ["in:us-locations"]}}
                    ]
                }
            },
        },
        "own": {(TENANT_A, RSU): {"spec": {"rules": [{"allowAll": True}]}}},
        "workloads": {
            "us": [
                {
                    "name": WORKLOAD,
                    "displayName": "tenant workload",
                    "complianceRegime": "IL5",
                    "resources": [
                        {"resourceId": 100, "resourceType": "CONSUMER_FOLDER"}
                    ],
                    "kmsSettings": {"nextRotationTime": "2027-01-01T00:00:00Z"},
                    "complianceStatus": {"activeViolationCount": 2},
                }
            ]
        },
        "violations": {
            WORKLOAD: [
                {
                    "name": f"{WORKLOAD}/violations/v1",
                    "state": "UNRESOLVED",
                    "category": "ORG_POLICY",
                    "nonCompliantOrgPolicy": f"{TENANT_A}/policies/{RSU}",
                    "acknowledged": False,
                    "beginTime": "2026-11-01T00:00:00Z",
                },
                {
                    "name": f"{WORKLOAD}/violations/v2",
                    "state": "UNRESOLVED",
                    "category": "ORG_POLICY",
                    "nonCompliantOrgPolicy": f"{TENANT_A}/policies/{RSU}",
                    "acknowledged": True,
                },
                {
                    "name": f"{WORKLOAD}/violations/v3",
                    "state": "RESOLVED",
                    "category": "RESOURCE",
                },
            ]
        },
        "updates": {
            WORKLOAD: [
                {
                    "name": f"{WORKLOAD}/updates/u1",
                    "state": "AVAILABLE",
                    "createTime": "2026-11-02T00:00:00Z",
                    "details": {
                        "orgPolicyUpdate": {
                            "suggestedPolicy": {
                                "constraint": f"constraints/{RSU}",
                                "resource": TENANTS,
                            }
                        }
                    },
                },
                {"name": f"{WORKLOAD}/updates/u0", "state": "APPLIED"},
            ]
        },
        "deny_list": {
            f"cloudresourcemanager.googleapis.com/{ORG}": [{"name": DENY_ORG}],
            "cloudresourcemanager.googleapis.com/folders/100": [
                {"name": DENY_FOLDER}
            ],
        },
        "deny": {
            DENY_ORG: {
                "name": DENY_ORG,
                "displayName": "Platform logging",
                "rules": [
                    {
                        "denyRule": {
                            "deniedPrincipals": [
                                "principalSet://goog/public:all"
                            ],
                            "exceptionPrincipals": [
                                "principalSet://goog/group/admins@example.com",
                                "principal://goog/subject/alice@example.com",
                            ],
                            "deniedPermissions": [
                                "logging.googleapis.com/sinks.delete"
                            ],
                            "denialCondition": {
                                "expression": "resource.matchTag('x', 'y')"
                            },
                        }
                    }
                ],
            },
            DENY_FOLDER: {
                "name": DENY_FOLDER,
                "rules": [
                    {
                        "denyRule": {
                            "deniedPrincipals": [
                                "principalSet://goog/public:all"
                            ],
                            "deniedPermissions": [
                                "secretmanager.googleapis.com/secrets.delete"
                            ],
                        }
                    }
                ],
            },
        },
        "buckets": {
            ORG: [
                {"name": f"{ORG}/locations/global/buckets/_Required"},
                {"name": f"{ORG}/locations/global/buckets/_Default"},
            ],
            f"projects/{PLATFORM_PROJECT}": [
                {
                    "name": f"projects/{PLATFORM_PROJECT}/locations/us-east4"
                    "/buckets/_Required"
                },
                {
                    "name": f"projects/{PLATFORM_PROJECT}/locations/us-east4"
                    "/buckets/_Default"
                },
            ],
        },
        "activity": [
            _entry("bob@example.com", "logging.googleapis.com"),
            _entry("bob@example.com", "logging.googleapis.com"),
            _entry("alice@example.com", "logging.googleapis.com"),
            _entry(
                "deployer@platform-iac.iam.gserviceaccount.com",
                "pubsub.googleapis.com",
            ),
        ],
        "policy_denied": [
            _vpcsc_entry(dry_run=False),
            _vpcsc_entry(dry_run=True),
            _vpcsc_entry(dry_run=True),
        ],
        "access_policies": [{"name": "accessPolicies/9", "title": "org"}],
        "perimeters": {
            "accessPolicies/9": [
                {
                    "name": "accessPolicies/9/servicePerimeters/tenants",
                    "title": "tenants",
                    "useExplicitDryRunSpec": True,
                    "status": {
                        "resources": ["projects/3001"],
                        "restrictedServices": ["storage.googleapis.com"],
                        "ingressPolicies": [
                            {
                                "ingressFrom": {
                                    "identityType": "ANY_IDENTITY",
                                    "sources": [{"accessLevel": "*"}],
                                },
                                "ingressTo": {
                                    "resources": ["*"],
                                    "operations": [{"serviceName": STORAGE}],
                                },
                            }
                        ],
                    },
                    "spec": {
                        "resources": ["projects/3001"],
                        "restrictedServices": [
                            "bigquery.googleapis.com",
                            "storage.googleapis.com",
                        ],
                    },
                }
            ]
        },
        "triggers": {
            (TENANT_PROJECT, "global"): [
                {"id": "t1", "name": "deploy", "filename": "cloudbuild.yaml"},
                {
                    "id": "t2",
                    "name": "plan",
                    "serviceAccount": (
                        "projects/tenant-a-prj/serviceAccounts/"
                        "ci@tenant-a-prj.iam.gserviceaccount.com"
                    ),
                },
            ],
            (PLATFORM_PROJECT, "global"): [],
        },
        "pools": {
            TENANT_PROJECT: [
                {"name": POOL, "state": "ACTIVE"},
                {
                    "name": "projects/3001/locations/global/"
                    "workloadIdentityPools/tenant-a-prj.svc.id.goog"
                },
            ]
        },
        "providers": {
            POOL: [
                {
                    "name": f"{POOL}/providers/github",
                    "state": "ACTIVE",
                    "oidc": {
                        "issuerUri": "https://token.actions.githubusercontent.com"
                    },
                    "attributeMapping": {"google.subject": "assertion.sub"},
                },
                {
                    "name": f"{POOL}/providers/gitlab",
                    "state": "ACTIVE",
                    "oidc": {"issuerUri": "https://gitlab.example.com"},
                    "attributeCondition": "assertion.project_path == 'a/b'",
                },
            ]
        },
        "memberships": {
            TENANT_PROJECT: [
                {
                    "name": "projects/tenant-a-prj/locations/us-east4/"
                    "memberships/gke-1",
                    "state": {"code": "READY"},
                    "endpoint": {
                        "gkeCluster": {
                            "resourceLink": "//container.googleapis.com/"
                            "projects/tenant-a-prj/locations/us-east4/"
                            "clusters/gke-1"
                        }
                    },
                }
            ]
        },
    }


def _entry(email, service):
    return {
        "protoPayload": {
            "serviceName": service,
            "authenticationInfo": {"principalEmail": email},
        }
    }


def _vpcsc_entry(dry_run):
    return {
        "protoPayload": {
            "serviceName": "bigquery.googleapis.com",
            "metadata": {
                "dryRun": dry_run,
                "violationReason": "RESOURCES_NOT_IN_SAME_SERVICE_PERIMETER",
            },
        }
    }


@dataclasses.dataclass
class FakeAuditApi:
    """In-memory `AuditApi` that records every call."""

    state: dict[str, Any] = dataclasses.field(default_factory=_sample)
    errors: dict[Any, Exception] = dataclasses.field(default_factory=dict)
    calls: list[tuple[str, Any]] = dataclasses.field(default_factory=list)
    credentials: object = "fake-credentials"
    transport: str = "grpc"

    def _call(self, method, arg=None):
        self.calls.append((method, arg))
        for key in ((method, arg), method):
            if key in self.errors:
                raise self.errors[key]

    def clean(self):
        """Removes every condition that produces a finding."""
        self.state["violations"] = {WORKLOAD: []}
        self.state["updates"] = {WORKLOAD: []}
        self.state["effective"] = {}
        self.state["deny"][DENY_FOLDER]["rules"][0]["denyRule"][
            "exceptionPrincipals"
        ] = ["principalSet://goog/group/admins@example.com"]
        perimeter = self.state["perimeters"]["accessPolicies/9"][0]
        perimeter["useExplicitDryRunSpec"] = False
        perimeter["status"]["resources"] = ["projects/3000", "projects/3001"]
        perimeter["status"]["ingressPolicies"] = []
        self.state["triggers"][(TENANT_PROJECT, "global")] = []
        for provider in self.state["providers"][POOL]:
            provider["attributeCondition"] = "true"
        return self

    def get_folder(self, name):
        self._call("get_folder", name)
        for children in self.state["folders"].values():
            for child in children:
                if child["name"] == name:
                    return copy.deepcopy(child)
        return None

    def list_folders(self, parent):
        self._call("list_folders", parent)
        return copy.deepcopy(self.state["folders"].get(parent, []))

    def list_projects(self, parent):
        self._call("list_projects", parent)
        return copy.deepcopy(self.state["projects"].get(parent, []))

    def get_project(self, project):
        self._call("get_project", project)
        for children in self.state["projects"].values():
            for child in children:
                if project in (child["projectId"], child["name"][9:]):
                    return copy.deepcopy(child)
        return self.state.get("extra_projects", {}).get(project)

    def effective_policy(self, resource, constraint):
        self._call("effective_policy", resource)
        return copy.deepcopy(
            self.state["effective"].get((resource, constraint), {})
        )

    def own_policy(self, resource, constraint):
        self._call("own_policy", resource)
        return copy.deepcopy(self.state["own"].get((resource, constraint)))

    def enabled_services(self, project):
        self._call("enabled_services", project)
        return sorted(self.state["services"].get(project, []))

    def list_workloads(self, org_id, location):
        self._call("list_workloads", location)
        return copy.deepcopy(self.state["workloads"].get(location, []))

    def list_violations(self, workload, limit):
        self._call("list_violations", workload)
        return copy.deepcopy(self.state["violations"].get(workload, []))[:limit]

    def list_workload_updates(self, workload):
        self._call("list_workload_updates", workload)
        return copy.deepcopy(self.state["updates"].get(workload, []))

    def list_deny_policies(self, attachment_point):
        self._call("list_deny_policies", attachment_point)
        return copy.deepcopy(self.state["deny_list"].get(attachment_point, []))

    def get_deny_policy(self, name):
        self._call("get_deny_policy", name)
        return copy.deepcopy(self.state["deny"].get(name))

    def list_log_buckets(self, parent):
        self._call("list_log_buckets", parent)
        return copy.deepcopy(self.state["buckets"].get(parent, []))

    def list_log_entries(self, resource_names, log_filter, limit):
        self._call("list_log_entries", tuple(resource_names))
        key = "activity" if "activity" in log_filter else "policy_denied"
        return copy.deepcopy(self.state[key])[:limit]

    def list_access_policies(self, org_id):
        self._call("list_access_policies", org_id)
        return copy.deepcopy(self.state["access_policies"])

    def list_perimeters(self, access_policy):
        self._call("list_perimeters", access_policy)
        return copy.deepcopy(self.state["perimeters"].get(access_policy, []))

    def list_build_triggers(self, project, location):
        self._call("list_build_triggers", project)
        return copy.deepcopy(
            self.state["triggers"].get((project, location), [])
        )

    def list_wif_pools(self, project):
        self._call("list_wif_pools", project)
        return copy.deepcopy(self.state["pools"].get(project, []))

    def list_wif_providers(self, pool):
        self._call("list_wif_providers", pool)
        return copy.deepcopy(self.state["providers"].get(pool, []))

    def list_memberships(self, project):
        self._call("list_memberships", project)
        return copy.deepcopy(self.state["memberships"].get(project, []))
