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

"""Read-only Google Cloud operations that the audit collectors use.

Collectors depend only on the `AuditApi` protocol. Every method returns
resources in their REST JSON shape (camelCase keys), so the live gRPC and
REST paths and the in-memory test fake all feed the same parsers. Methods
raise the `stellar_engine.gcp.api` error types: `AccessDeniedError` when
the caller lacks permission, `CloudError` for any other failed call. A
missing resource returns None or an empty list.
"""

from typing import Any, Protocol

Json = dict[str, Any]


class AuditApi(Protocol):
    """List and get calls behind `stellar audit`. Nothing here mutates."""

    def get_folder(self, name: str) -> Json | None:
        """Returns a Resource Manager folder (`folders/<id>`)."""
        ...

    def list_folders(self, parent: str) -> list[Json]:
        """Returns the active folders directly under a folder or org."""
        ...

    def list_projects(self, parent: str) -> list[Json]:
        """Returns the active projects directly under a folder or org."""
        ...

    def get_project(self, project: str) -> Json | None:
        """Returns a project by ID or number."""
        ...

    def effective_policy(self, resource: str, constraint: str) -> Json:
        """Returns the effective organization policy on a resource."""
        ...

    def own_policy(self, resource: str, constraint: str) -> Json | None:
        """Returns the policy set on the resource itself, or None."""
        ...

    def enabled_services(self, project: str) -> list[str]:
        """Returns the enabled service names of a project, sorted."""
        ...

    def list_workloads(self, org_id: str, location: str) -> list[Json]:
        """Returns the Assured Workloads workloads in one location."""
        ...

    def list_violations(self, workload: str, limit: int) -> list[Json]:
        """Returns up to `limit` violations of a workload."""
        ...

    def list_workload_updates(self, workload: str) -> list[Json]:
        """Returns the updates (pending and applied) of a workload."""
        ...

    def list_deny_policies(self, attachment_point: str) -> list[Json]:
        """Returns deny policy metadata attached to a resource.

        Args:
            attachment_point: Full resource name such as
                `cloudresourcemanager.googleapis.com/organizations/123`.
        """
        ...

    def get_deny_policy(self, name: str) -> Json | None:
        """Returns one deny policy with its rules."""
        ...

    def list_log_buckets(self, parent: str) -> list[Json]:
        """Returns the log buckets of a project, folder, or org."""
        ...

    def list_log_entries(
        self, resource_names: list[str], log_filter: str, limit: int
    ) -> list[Json]:
        """Returns up to `limit` log entries, newest first."""
        ...

    def list_access_policies(self, org_id: str) -> list[Json]:
        """Returns the Access Context Manager policies of an org."""
        ...

    def list_perimeters(self, access_policy: str) -> list[Json]:
        """Returns the service perimeters of an access policy."""
        ...

    def list_build_triggers(self, project: str, location: str) -> list[Json]:
        """Returns the Cloud Build triggers in one location."""
        ...

    def list_wif_pools(self, project: str) -> list[Json]:
        """Returns the workload identity pools of a project."""
        ...

    def list_wif_providers(self, pool: str) -> list[Json]:
        """Returns the providers of a workload identity pool."""
        ...

    def list_memberships(self, project: str) -> list[Json]:
        """Returns the fleet memberships of a project in every location."""
        ...
