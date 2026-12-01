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

"""Live `AuditApi` backed by Google Cloud REST APIs and client libraries.

Every call is a read: `get`, `list`, `getEffectivePolicy`, or the Cloud
Logging `entries:list` method, which reads entries over POST. Requests use
Application Default Credentials and the CA bundle and proxy that
`stellar_engine.gcp.live.detect_network_config` finds, so the audit works
behind the same TLS-inspecting proxies as `stellar preflight`.

With the `grpc` transport, Resource Manager, Organization Policy, and
Service Usage calls use their installed client libraries over gRPC. The
other APIs have no installed client library and always use REST, which is
also what the `rest` transport selects for every call.
"""

from collections.abc import Callable, Mapping
import functools
from importlib import util as importlib_util
import logging
import re
import threading
from typing import Any
from urllib import parse

from google.api_core import exceptions as api_exceptions
import google.auth
from google.auth import credentials as auth_credentials
from google.auth import exceptions as auth_exceptions
from google.auth.transport import requests as auth_requests
from google.cloud import orgpolicy_v2
from google.cloud import resourcemanager_v3
from google.cloud import service_usage_v1
import requests
from requests import adapters as requests_adapters
from urllib3.util import retry as urllib3_retry

from stellar_engine.audit import api as audit_api
from stellar_engine.gcp import api
from stellar_engine.gcp import live

_LOGGER = logging.getLogger(__name__)
_SCOPES = ("https://www.googleapis.com/auth/cloud-platform",)
_CRM = "https://cloudresourcemanager.googleapis.com/v3"
_ORGPOLICY = "https://orgpolicy.googleapis.com/v2"
_SERVICEUSAGE = "https://serviceusage.googleapis.com/v1"
_IAM_V1 = "https://iam.googleapis.com/v1"
_IAM_V2 = "https://iam.googleapis.com/v2"
_LOGGING = "https://logging.googleapis.com/v2"
_ACM = "https://accesscontextmanager.googleapis.com/v1"
_BUILD = "https://cloudbuild.googleapis.com/v1"
_GKEHUB = "https://gkehub.googleapis.com/v1"
_TIMEOUT_SECONDS = 30
_MAX_PAGES = 1000
_HTTP_NOT_FOUND = 404
_HTTP_DENIED = (401, 403)
_PAGE_SIZE = 100
_LOG_PAGE_SIZE = 1000
# Resource names come from flags or from Google API responses and go into
# URL paths, so anything outside this set, or a `..` segment, is refused.
_SAFE_NAME = re.compile(r"^[A-Za-z0-9._~%:@-]+(?:/[A-Za-z0-9._~%:@-]+)*$")
_LOCATION = re.compile(r"^[a-z0-9-]+$")


def _checked(name: str) -> str:
    """Returns `name` if it is safe to place in a URL path."""
    lowered = name.lower()
    if (
        not _SAFE_NAME.fullmatch(name)
        or ".." in name.split("/")
        or "%2e" in lowered
    ):
        raise api.CloudError(f"Refusing unexpected resource name {name!r}.")
    return name


def _denied_from_body(body: Any, fallback: str) -> api.CloudError:
    """Converts a REST 401 or 403 body into a facade error."""
    raw_error = body.get("error") if isinstance(body, dict) else None
    error = raw_error if isinstance(raw_error, dict) else {}
    for detail in error.get("details") or []:
        if not isinstance(detail, dict):
            continue
        if detail.get("reason") == "SERVICE_DISABLED":
            metadata = detail.get("metadata") or {}
            consumer = metadata.get("consumer") or "unknown"
            return api.ApiDisabledError(
                str(metadata.get("service") or "unknown"),
                str(consumer).removeprefix("projects/"),
            )
    return api.AccessDeniedError(error.get("message") or fallback)


def _grpc_error(error: api_exceptions.GoogleAPICallError) -> api.CloudError:
    """Converts a client library error into a facade error."""
    if error.reason == "SERVICE_DISABLED":
        metadata = error.metadata or {}
        return api.ApiDisabledError(
            metadata.get("service", "unknown"),
            metadata.get("consumer", "unknown").removeprefix("projects/"),
        )
    message = (getattr(error, "message", None) or str(error)).splitlines()
    first = message[0] if message else type(error).__name__
    if isinstance(
        error, api_exceptions.Forbidden | api_exceptions.Unauthorized
    ):
        return api.AccessDeniedError(first)
    return api.CloudError(first)


def _to_json(message: Any) -> audit_api.Json:
    """Converts a proto-plus message to its REST JSON shape."""
    return type(message).to_dict(
        message, use_integers_for_enums=False, preserving_proto_field_name=False
    )


def _grpc[T](method: Callable[..., T]) -> Callable[..., T]:
    """Decorates a gRPC read to translate client library errors."""

    @functools.wraps(method)
    def wrapper(*args: Any, **kwargs: Any) -> T:
        try:
            return method(*args, **kwargs)
        except auth_exceptions.RefreshError as error:
            raise api.CredentialsError(str(error)) from error
        except api_exceptions.GoogleAPICallError as error:
            raise _grpc_error(error) from error

    return wrapper


class _ThreadSafeCredentials(auth_credentials.Credentials):
    """Serializes token refresh and header application across worker threads."""

    def __init__(self, inner: Any, lock: threading.RLock | None = None) -> None:
        self._inner = inner
        self._lock = lock or threading.RLock()

    @property
    def token(self) -> Any:
        with self._lock:
            return getattr(self._inner, "token", None)

    @property
    def expiry(self) -> Any:
        with self._lock:
            return getattr(self._inner, "expiry", None)

    @property
    def valid(self) -> bool:
        with self._lock:
            return bool(self._inner.valid)

    @property
    def expired(self) -> Any:
        with self._lock:
            return bool(self._inner.expired)

    @property
    def token_state(self) -> Any:
        with self._lock:
            return self._inner.token_state

    @property
    def quota_project_id(self) -> Any:
        return getattr(self._inner, "quota_project_id", None)

    @property
    def universe_domain(self) -> str:
        return getattr(
            self._inner,
            "universe_domain",
            auth_credentials.DEFAULT_UNIVERSE_DOMAIN,
        )

    def get_cred_info(self) -> Any:
        return self._inner.get_cred_info()

    def apply(self, headers: Any, token: Any = None) -> None:
        with self._lock:
            self._inner.apply(headers, token=token)

    def refresh(self, request: Any) -> None:
        # Read without acquiring self._lock so concurrent callers record the
        # pre-refresh token before waiting on an in-flight refresh.
        seen_token = getattr(self._inner, "token", None)
        with self._lock:
            current_token = getattr(self._inner, "token", None)
            if (
                current_token is not None
                and current_token != seen_token
                and getattr(self._inner, "valid", False)
            ):
                return
            self._inner.refresh(request)

    def before_request(
        self, request: Any, method: str, url: str, headers: Any
    ) -> None:
        with self._lock:
            self._inner.before_request(request, method, url, headers)

    def __getattr__(self, name: str) -> Any:
        return getattr(self._inner, name)


class LiveAuditApi:
    """Reads Google Cloud with Application Default Credentials."""

    def __init__(
        self,
        transport: str | None = None,
        *,
        quota_project: str | None = None,
        environ: Mapping[str, str] | None = None,
        network_config: live.NetworkConfig | None = None,
        session: Any = None,
        clients: Mapping[str, Any] | None = None,
    ) -> None:
        """Initializes the facade.

        Args:
            transport: `grpc` or `rest`, or None to read
                `STELLAR_GCP_TRANSPORT` and default to `grpc`.
            quota_project: Project billed for quota, sent as
                `X-Goog-User-Project`, which user credentials need for the
                Assured Workloads and Access Context Manager APIs.
            environ: Environment mapping for transport and network
                detection, defaulting to `os.environ`.
            network_config: Pre-resolved CA bundle and proxies.
            session: Authorized HTTP session to use instead of building one;
                tests pass a fake.
            clients: Client library instances keyed by `folders`,
                `projects`, `orgpolicy`, and `serviceusage`; tests pass
                fakes.

        Raises:
            ValueError: If the transport is not `grpc` or `rest`.
        """
        self._transport = live.resolve_transport(transport, environ=environ)
        self._quota_project = quota_project
        self._environ = environ
        self._lock = threading.RLock()
        self._thread_local = threading.local()
        self._credentials_cache: Any = None
        self._network_cache = network_config
        self._session_override = session
        self._clients = dict(clients or {})
        self._warnings: list[str] = []

    @property
    def transport(self) -> str:
        """Returns the active transport."""
        return self._transport

    def _record_warning(self, message: str) -> None:
        _LOGGER.warning("%s", message)
        with self._lock:
            self._warnings.append(message)

    def consume_warnings(self) -> list[str]:
        """Returns and clears warnings recorded during pagination."""
        with self._lock:
            drained = list(self._warnings)
            self._warnings.clear()
            return drained

    @property
    def credentials(self) -> Any:
        """Returns Application Default Credentials with the quota project.

        Raises:
            CredentialsError: When no credentials are configured.
        """
        with self._lock:
            if self._credentials_cache is None:
                try:
                    creds, _ = google.auth.default(scopes=_SCOPES)
                except auth_exceptions.DefaultCredentialsError as error:
                    raise api.CredentialsError(str(error)) from error
                if self._quota_project and hasattr(creds, "with_quota_project"):
                    creds = creds.with_quota_project(self._quota_project)
                self._credentials_cache = _ThreadSafeCredentials(
                    creds, self._lock
                )
            return self._credentials_cache

    def _network_config(self) -> live.NetworkConfig:
        with self._lock:
            if self._network_cache is None:
                self._network_cache = live.detect_network_config(
                    environ=self._environ
                )
            return self._network_cache

    def _configure(self, session: requests.Session) -> requests.Session:
        config = self._network_config()
        if config.ca_bundle:
            session.verify = config.ca_bundle
        if config.proxies:
            socks = any(
                parse.urlsplit(url).scheme.lower().startswith("socks")
                for url in config.proxies.values()
            )
            if socks and importlib_util.find_spec("socks") is None:
                raise api.CloudError(
                    "A SOCKS proxy is configured, but PySocks is not "
                    "installed. Install PySocks or configure an HTTP proxy."
                )
            session.proxies.update(config.proxies)
        retries = urllib3_retry.Retry(
            total=3,
            backoff_factor=0.5,
            status_forcelist=(429, 500, 502, 503, 504),
            # entries:list is the only POST, and it only reads.
            allowed_methods=frozenset({"GET", "POST"}),
        )
        session.mount(
            "https://", requests_adapters.HTTPAdapter(max_retries=retries)
        )
        return session

    @property
    def _session(self) -> Any:
        if self._session_override is not None:
            return self._session_override
        session = getattr(self._thread_local, "session", None)
        if session is None:
            auth_request = auth_requests.Request(
                self._configure(requests.Session())
            )
            session = self._configure(
                auth_requests.AuthorizedSession(
                    self.credentials, auth_request=auth_request
                )
            )
            self._thread_local.session = session
        return session

    def _client(self, key: str, factory: Callable[..., Any]) -> Any:
        with self._lock:
            if key not in self._clients:
                self._clients[key] = factory(
                    credentials=self.credentials, transport=live.TRANSPORT_GRPC
                )
            return self._clients[key]

    @property
    def _use_grpc(self) -> bool:
        return self._transport == live.TRANSPORT_GRPC

    def _request(
        self,
        method: str,
        url: str,
        params: Mapping[str, Any] | None = None,
        body: Any = None,
        *,
        allow_not_found: bool = False,
    ) -> Any:
        try:
            response = self._session.request(
                method, url, params=params, json=body, timeout=_TIMEOUT_SECONDS
            )
        except auth_exceptions.RefreshError as error:
            raise api.CredentialsError(str(error)) from error
        except requests.RequestException as error:
            raise api.CloudError(f"{type(error).__name__} for {url}") from error
        if allow_not_found and response.status_code == _HTTP_NOT_FOUND:
            return None
        try:
            payload = response.json()
        except ValueError:
            payload = None
        if response.status_code in _HTTP_DENIED:
            raise _denied_from_body(payload, f"HTTP {response.status_code}")
        if not response.ok:
            message = ""
            if isinstance(payload, dict):
                raw_error = payload.get("error")
                if isinstance(raw_error, dict):
                    message = str(raw_error.get("message", ""))
                elif raw_error is not None:
                    message = str(raw_error)
            raise api.CloudError(
                f"HTTP {response.status_code} from {url}: {message[:200]}"
            )
        return payload if payload is not None else {}

    def _get(
        self,
        url: str,
        params: Mapping[str, Any] | None = None,
        *,
        allow_not_found: bool = False,
    ) -> Any:
        return self._request(
            "GET", url, params=params, allow_not_found=allow_not_found
        )

    def _pages(
        self,
        url: str,
        key: str,
        params: Mapping[str, Any] | None = None,
        limit: int | None = None,
    ) -> list[audit_api.Json]:
        items: list[audit_api.Json] = []
        query = dict(params or {})
        for _ in range(_MAX_PAGES):
            data = self._get(url, query)
            items.extend(data.get(key) or [])
            token = data.get("nextPageToken")
            if not token or (limit is not None and len(items) >= limit):
                break
            query["pageToken"] = token
        else:
            self._record_warning(
                f"Pagination stopped after {_MAX_PAGES} pages from {url}; "
                "results may be incomplete."
            )
        return items if limit is None else items[:limit]

    def _grpc_collect(
        self,
        pager: Any,
        items_attr: str,
        label: str,
        *,
        page_size: int = _PAGE_SIZE,
    ) -> list[Any]:
        if hasattr(pager, "pages"):
            items: list[Any] = []
            for page_index, page in enumerate(pager.pages, start=1):
                items.extend(getattr(page, items_attr, ()))
                if page_index >= _MAX_PAGES:
                    if getattr(page, "next_page_token", ""):
                        self._record_warning(
                            f"gRPC pagination stopped after {_MAX_PAGES} pages "
                            f"from {label}; results may be incomplete."
                        )
                    break
            return items
        max_items = _MAX_PAGES * page_size
        items = []
        for item in pager:
            if len(items) >= max_items:
                self._record_warning(
                    f"gRPC pagination stopped after {_MAX_PAGES} pages "
                    f"from {label}; results may be incomplete."
                )
                break
            items.append(item)
        return items

    # Resource Manager.

    def get_folder(self, name: str) -> audit_api.Json | None:
        """See `AuditApi.get_folder`."""
        if self._use_grpc:
            return self._grpc_get_folder(_checked(name))
        return self._get(f"{_CRM}/{_checked(name)}", allow_not_found=True)

    @_grpc
    def _grpc_get_folder(self, name: str) -> audit_api.Json | None:
        client = self._client("folders", resourcemanager_v3.FoldersClient)
        try:
            return _to_json(client.get_folder(name=name))
        except api_exceptions.NotFound:
            return None

    def list_folders(self, parent: str) -> list[audit_api.Json]:
        """See `AuditApi.list_folders`."""
        if self._use_grpc:
            return self._grpc_list_folders(_checked(parent))
        return self._pages(
            f"{_CRM}/folders",
            "folders",
            {"parent": _checked(parent), "pageSize": _PAGE_SIZE},
        )

    @_grpc
    def _grpc_list_folders(self, parent: str) -> list[audit_api.Json]:
        client = self._client("folders", resourcemanager_v3.FoldersClient)
        pager = client.list_folders(parent=parent)
        return [
            _to_json(f)
            for f in self._grpc_collect(
                pager, "folders", f"folders.list({parent})"
            )
        ]

    def list_projects(self, parent: str) -> list[audit_api.Json]:
        """See `AuditApi.list_projects`."""
        if self._use_grpc:
            return self._grpc_list_projects(_checked(parent))
        return self._pages(
            f"{_CRM}/projects",
            "projects",
            {"parent": _checked(parent), "pageSize": _PAGE_SIZE},
        )

    @_grpc
    def _grpc_list_projects(self, parent: str) -> list[audit_api.Json]:
        client = self._client("projects", resourcemanager_v3.ProjectsClient)
        pager = client.list_projects(parent=parent)
        return [
            _to_json(p)
            for p in self._grpc_collect(
                pager, "projects", f"projects.list({parent})"
            )
        ]

    def get_project(self, project: str) -> audit_api.Json | None:
        """See `AuditApi.get_project`."""
        name = f"projects/{_checked(project)}"
        if self._use_grpc:
            return self._grpc_get_project(name)
        return self._get(f"{_CRM}/{name}", allow_not_found=True)

    @_grpc
    def _grpc_get_project(self, name: str) -> audit_api.Json | None:
        client = self._client("projects", resourcemanager_v3.ProjectsClient)
        try:
            return _to_json(client.get_project(name=name))
        except api_exceptions.NotFound:
            return None

    # Organization Policy.

    def effective_policy(
        self, resource: str, constraint: str
    ) -> audit_api.Json:
        """See `AuditApi.effective_policy`."""
        name = f"{_checked(resource)}/policies/{_checked(constraint)}"
        if self._use_grpc:
            return self._grpc_effective_policy(name)
        return (
            self._get(
                f"{_ORGPOLICY}/{name}:getEffectivePolicy", allow_not_found=True
            )
            or {}
        )

    @_grpc
    def _grpc_effective_policy(self, name: str) -> audit_api.Json:
        client = self._client("orgpolicy", orgpolicy_v2.OrgPolicyClient)
        try:
            return _to_json(client.get_effective_policy(name=name))
        except api_exceptions.NotFound:
            return {}

    def own_policy(
        self, resource: str, constraint: str
    ) -> audit_api.Json | None:
        """See `AuditApi.own_policy`."""
        name = f"{_checked(resource)}/policies/{_checked(constraint)}"
        if self._use_grpc:
            return self._grpc_own_policy(name)
        return self._get(f"{_ORGPOLICY}/{name}", allow_not_found=True)

    @_grpc
    def _grpc_own_policy(self, name: str) -> audit_api.Json | None:
        client = self._client("orgpolicy", orgpolicy_v2.OrgPolicyClient)
        try:
            return _to_json(client.get_policy(name=name))
        except api_exceptions.NotFound:
            return None

    # Service Usage.

    def enabled_services(self, project: str) -> list[str]:
        """See `AuditApi.enabled_services`."""
        parent = f"projects/{_checked(project)}"
        if self._use_grpc:
            return self._grpc_enabled_services(parent)
        services = self._pages(
            f"{_SERVICEUSAGE}/{parent}/services",
            "services",
            {"filter": "state:ENABLED", "pageSize": 200},
        )
        return sorted(
            str(name)
            for s in services
            if (name := (s.get("config") or {}).get("name"))
        )

    @_grpc
    def _grpc_enabled_services(self, parent: str) -> list[str]:
        client = self._client(
            "serviceusage", service_usage_v1.ServiceUsageClient
        )
        pager = client.list_services(
            request={
                "parent": parent,
                "filter": "state:ENABLED",
                "page_size": 200,
            }
        )
        services = self._grpc_collect(
            pager, "services", f"services.list({parent})", page_size=200
        )
        return sorted(
            str(name)
            for service in services
            if (name := getattr(getattr(service, "config", None), "name", ""))
        )

    # Assured Workloads, which serves each location on its own host.

    @staticmethod
    def _aw_host(location: str) -> str:
        if not _LOCATION.fullmatch(location):
            raise api.CloudError(f"Refusing unexpected location {location!r}.")
        return f"https://{location}-assuredworkloads.googleapis.com/v1"

    @staticmethod
    def _workload_location(workload: str) -> str:
        parts = workload.split("/")
        if len(parts) < 4 or parts[2] != "locations":  # noqa: PLR2004
            raise api.CloudError(f"Unexpected workload name {workload!r}.")
        return parts[3]

    def list_workloads(
        self, org_id: str, location: str
    ) -> list[audit_api.Json]:
        """See `AuditApi.list_workloads`."""
        parent = f"organizations/{_checked(org_id)}/locations/{location}"
        return self._pages(
            f"{self._aw_host(location)}/{parent}/workloads",
            "workloads",
            {"pageSize": _PAGE_SIZE},
        )

    def list_violations(
        self, workload: str, limit: int
    ) -> list[audit_api.Json]:
        """See `AuditApi.list_violations`."""
        host = self._aw_host(self._workload_location(workload))
        return self._pages(
            f"{host}/{_checked(workload)}/violations",
            "violations",
            {
                "filter": "state=UNRESOLVED OR state=EXCEPTION",
                "pageSize": min(limit, _PAGE_SIZE),
            },
            limit=limit,
        )

    def list_workload_updates(self, workload: str) -> list[audit_api.Json]:
        """See `AuditApi.list_workload_updates`."""
        host = self._aw_host(self._workload_location(workload))
        return self._pages(
            f"{host}/{_checked(workload)}/updates",
            "workloadUpdates",
            {"pageSize": _PAGE_SIZE},
        )

    # IAM Deny (IAM v2).

    def list_deny_policies(self, attachment_point: str) -> list[audit_api.Json]:
        """See `AuditApi.list_deny_policies`."""
        encoded = parse.quote(_checked(attachment_point), safe="")
        return self._pages(
            f"{_IAM_V2}/policies/{encoded}/denypolicies",
            "policies",
            {"pageSize": _PAGE_SIZE},
        )

    def get_deny_policy(self, name: str) -> audit_api.Json | None:
        """See `AuditApi.get_deny_policy`."""
        return self._get(f"{_IAM_V2}/{_checked(name)}", allow_not_found=True)

    # Cloud Logging.

    def list_log_buckets(self, parent: str) -> list[audit_api.Json]:
        """See `AuditApi.list_log_buckets`."""
        return self._pages(
            f"{_LOGGING}/{_checked(parent)}/locations/-/buckets",
            "buckets",
            {"pageSize": _PAGE_SIZE},
        )

    def list_log_entries(
        self, resource_names: list[str], log_filter: str, limit: int
    ) -> list[audit_api.Json]:
        """See `AuditApi.list_log_entries`."""
        body: dict[str, Any] = {
            "resourceNames": [_checked(name) for name in resource_names],
            "filter": log_filter,
            "orderBy": "timestamp desc",
            "pageSize": min(limit, _LOG_PAGE_SIZE),
        }
        entries: list[audit_api.Json] = []
        for _ in range(_MAX_PAGES):
            data = self._request("POST", f"{_LOGGING}/entries:list", body=body)
            entries.extend(data.get("entries") or [])
            token = data.get("nextPageToken")
            if not token or len(entries) >= limit:
                break
            body["pageToken"] = token
        else:
            self._record_warning(
                f"Log pagination stopped after {_MAX_PAGES} pages; "
                "results may be incomplete."
            )
        return entries[:limit]

    # Access Context Manager.

    def list_access_policies(self, org_id: str) -> list[audit_api.Json]:
        """See `AuditApi.list_access_policies`."""
        return self._pages(
            f"{_ACM}/accessPolicies",
            "accessPolicies",
            {
                "parent": f"organizations/{_checked(org_id)}",
                "pageSize": _PAGE_SIZE,
            },
        )

    def list_perimeters(self, access_policy: str) -> list[audit_api.Json]:
        """See `AuditApi.list_perimeters`."""
        return self._pages(
            f"{_ACM}/{_checked(access_policy)}/servicePerimeters",
            "servicePerimeters",
            {"pageSize": _PAGE_SIZE},
        )

    # Cloud Build, Workload Identity Federation, and fleets.

    def list_build_triggers(
        self, project: str, location: str
    ) -> list[audit_api.Json]:
        """See `AuditApi.list_build_triggers`."""
        if not _LOCATION.fullmatch(location):
            raise api.CloudError(f"Refusing unexpected location {location!r}.")
        parent = f"projects/{_checked(project)}/locations/{location}"
        return self._pages(
            f"{_BUILD}/{parent}/triggers", "triggers", {"pageSize": _PAGE_SIZE}
        )

    def list_wif_pools(self, project: str) -> list[audit_api.Json]:
        """See `AuditApi.list_wif_pools`."""
        parent = f"projects/{_checked(project)}/locations/global"
        return self._pages(
            f"{_IAM_V1}/{parent}/workloadIdentityPools",
            "workloadIdentityPools",
            {"pageSize": _PAGE_SIZE},
        )

    def list_wif_providers(self, pool: str) -> list[audit_api.Json]:
        """See `AuditApi.list_wif_providers`."""
        return self._pages(
            f"{_IAM_V1}/{_checked(pool)}/providers",
            "workloadIdentityPoolProviders",
            {"pageSize": _PAGE_SIZE},
        )

    def list_memberships(self, project: str) -> list[audit_api.Json]:
        """See `AuditApi.list_memberships`."""
        parent = f"projects/{_checked(project)}/locations/-"
        return self._pages(
            f"{_GKEHUB}/{parent}/memberships",
            "resources",
            {"pageSize": _PAGE_SIZE},
        )
