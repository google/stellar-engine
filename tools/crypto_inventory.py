#!/usr/bin/env python3
# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Lists the cryptography a Stellar Engine deployment uses.

Reads Cloud KMS crypto keys, SSL policies, VPN tunnels, and Certificate
Authority Service certificate authorities under an organization, folder, or
project through one read-only `gcloud asset list --content-type=resource`
call, then reports algorithms and TLS or IKE settings with flags for
post-quantum and classical asymmetric cryptography.

See docs/runbooks/crypto-inventory.md for required roles and how to read the
output.

Exit codes:
    0: The inventory was produced.
    2: CLI usage error, gcloud failure, or unparseable gcloud output.
"""

import argparse
from collections.abc import Callable, Iterable, Sequence
import json
import subprocess
import sys
from typing import Any

ASSET_TYPE_CRYPTO_KEY = "cloudkms.googleapis.com/CryptoKey"
ASSET_TYPE_SSL_POLICY = "compute.googleapis.com/SslPolicy"
ASSET_TYPE_VPN_TUNNEL = "compute.googleapis.com/VpnTunnel"
ASSET_TYPE_CA = "privateca.googleapis.com/CertificateAuthority"
# compute.googleapis.com/SslPolicy covers both global and regional SSL
# policies; Cloud Asset Inventory has no separate RegionSslPolicy type.
ASSET_TYPES: Sequence[str] = (
    ASSET_TYPE_CRYPTO_KEY,
    ASSET_TYPE_SSL_POLICY,
    ASSET_TYPE_VPN_TUNNEL,
    ASSET_TYPE_CA,
)

FLAG_POST_QUANTUM = "POST_QUANTUM"
FLAG_CLASSICAL_ASYMMETRIC = "CLASSICAL_ASYMMETRIC"
FLAG_PQ_KEX_DEFERRED = "PQ_KEX_DEFERRED"
FLAG_CLASSICAL_KEX = "CLASSICAL_KEX"

# Cloud KMS CryptoKeyVersionAlgorithm prefixes.
_PQ_KMS_PREFIXES = ("ML_KEM_", "KEM_XWING", "PQ_SIGN_")
_CLASSICAL_KMS_PREFIXES = ("RSA_", "EC_SIGN_", "KEM_ECDH_")
# Certificate Authority Service SignHashAlgorithm prefixes.
_CLASSICAL_CA_PREFIXES = ("RSA_", "EC_")

_SECTIONS = (
    (
        "crypto_keys",
        "Cloud KMS crypto keys",
        (
            ("NAME", "name"),
            ("PURPOSE", "purpose"),
            ("ALGORITHM", "algorithm"),
            ("PROTECTION", "protectionLevel"),
            ("ROTATION", "rotationPeriod"),
            ("FLAG", "flag"),
        ),
    ),
    (
        "ssl_policies",
        "SSL policies",
        (
            ("NAME", "name"),
            ("REGION", "region"),
            ("PROFILE", "profile"),
            ("MIN_TLS", "minTlsVersion"),
            ("PQ_KEX", "postQuantumKeyExchange"),
            ("FLAG", "flag"),
        ),
    ),
    (
        "vpn_tunnels",
        "VPN tunnels",
        (
            ("NAME", "name"),
            ("IKE", "ikeVersion"),
            ("PHASE1", "phase1"),
            ("PHASE2", "phase2"),
            ("FLAG", "flag"),
        ),
    ),
    (
        "certificate_authorities",
        "Certificate Authority Service CAs",
        (
            ("NAME", "name"),
            ("TYPE", "type"),
            ("STATE", "state"),
            ("ALGORITHM", "algorithm"),
            ("KMS_KEY_VERSION", "cloudKmsKeyVersion"),
            ("FLAG", "flag"),
        ),
    ),
)

Runner = Callable[..., subprocess.CompletedProcess]


class InventoryError(Exception):
    """Raised when gcloud fails or returns output that cannot be parsed."""


def build_command(
    scope_flag: str, scope_id: str, billing_project: str | None = None
) -> list[str]:
    """Returns the read-only gcloud command that lists the asset resources."""
    cmd = [
        "gcloud",
        "asset",
        "list",
        f"--{scope_flag}={scope_id}",
        f"--asset-types={','.join(ASSET_TYPES)}",
        "--content-type=resource",
        "--format=json",
    ]
    if billing_project:
        cmd.append(f"--billing-project={billing_project}")
    return cmd


def fetch_assets(
    cmd: Sequence[str], runner: Runner = subprocess.run
) -> list[dict[str, Any]]:
    """Runs gcloud and returns the decoded list of Asset objects."""
    try:
        proc = runner(list(cmd), capture_output=True, text=True, check=False)
    except FileNotFoundError as e:
        raise InventoryError("gcloud is not installed or not on PATH") from e
    if proc.returncode != 0:
        raise InventoryError(
            f"gcloud exited with code {proc.returncode}: "
            f"{(proc.stderr or '').strip()}"
        )
    try:
        assets = json.loads(proc.stdout or "[]")
    except json.JSONDecodeError as e:
        raise InventoryError(f"cannot parse gcloud output as JSON: {e}") from e
    if not isinstance(assets, list):
        raise InventoryError("gcloud output is not a JSON list of assets")
    return assets


def classify_kms_algorithm(algorithm: str | None) -> str | None:
    """Returns the flag for a Cloud KMS CryptoKeyVersionAlgorithm value."""
    if not algorithm:
        return None
    if algorithm.startswith(_PQ_KMS_PREFIXES):
        return FLAG_POST_QUANTUM
    if algorithm.startswith(_CLASSICAL_KMS_PREFIXES):
        return FLAG_CLASSICAL_ASYMMETRIC
    return None


def _short_name(asset: dict[str, Any]) -> str:
    """Strips the //service.googleapis.com/ prefix from an asset name."""
    name = asset.get("name") or ""
    if name.startswith("//"):
        name = name[2:].partition("/")[2]
    return name


def _data(asset: dict[str, Any]) -> dict[str, Any]:
    return (asset.get("resource") or {}).get("data") or {}


def _of_type(
    assets: Iterable[dict[str, Any]], asset_type: str
) -> list[dict[str, Any]]:
    return [a for a in assets if a.get("assetType") == asset_type]


def parse_crypto_keys(
    assets: Iterable[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Extracts Cloud KMS CryptoKey records."""
    records = []
    for asset in _of_type(assets, ASSET_TYPE_CRYPTO_KEY):
        data = _data(asset)
        template = data.get("versionTemplate") or {}
        algorithm = template.get("algorithm")
        records.append(
            {
                "name": _short_name(asset),
                "purpose": data.get("purpose"),
                "algorithm": algorithm,
                "protectionLevel": template.get("protectionLevel"),
                "rotationPeriod": data.get("rotationPeriod"),
                "flag": classify_kms_algorithm(algorithm),
            }
        )
    return sorted(records, key=lambda r: r["name"])


def parse_ssl_policies(
    assets: Iterable[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Extracts global and regional Compute Engine SslPolicy records."""
    records = []
    for asset in _of_type(assets, ASSET_TYPE_SSL_POLICY):
        data = _data(asset)
        region = data.get("region")
        pq_kex = data.get("postQuantumKeyExchange")
        records.append(
            {
                "name": _short_name(asset),
                "region": region.rsplit("/", 1)[-1] if region else None,
                "profile": data.get("profile"),
                "minTlsVersion": data.get("minTlsVersion"),
                "postQuantumKeyExchange": pq_kex,
                "flag": FLAG_PQ_KEX_DEFERRED if pq_kex == "DEFERRED" else None,
            }
        )
    return sorted(records, key=lambda r: r["name"])


def parse_vpn_tunnels(
    assets: Iterable[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Extracts Compute Engine VpnTunnel IKE settings."""
    records = []
    for asset in _of_type(assets, ASSET_TYPE_VPN_TUNNEL):
        data = _data(asset)
        cipher_suite = data.get("cipherSuite") or {}
        records.append(
            {
                "name": _short_name(asset),
                "ikeVersion": data.get("ikeVersion"),
                "phase1": cipher_suite.get("phase1"),
                "phase2": cipher_suite.get("phase2"),
                # Every Diffie-Hellman group Cloud VPN supports is classical.
                "flag": FLAG_CLASSICAL_KEX,
            }
        )
    return sorted(records, key=lambda r: r["name"])


def parse_certificate_authorities(
    assets: Iterable[dict[str, Any]],
    crypto_keys: Iterable[dict[str, Any]] = (),
) -> list[dict[str, Any]]:
    """Extracts CA Service CertificateAuthority key algorithms.

    A CA created with keySpec.cloudKmsKeyVersion has no algorithm in its own
    resource, so the algorithm comes from the matching crypto key in the same
    inventory when that key is in scope.
    """
    kms_algorithms = {k["name"]: k["algorithm"] for k in crypto_keys}
    records = []
    for asset in _of_type(assets, ASSET_TYPE_CA):
        data = _data(asset)
        key_spec = data.get("keySpec") or {}
        kms_version = key_spec.get("cloudKmsKeyVersion")
        algorithm = key_spec.get("algorithm")
        if algorithm:
            flag = (
                FLAG_CLASSICAL_ASYMMETRIC
                if algorithm.startswith(_CLASSICAL_CA_PREFIXES)
                else None
            )
        elif kms_version:
            key_name = kms_version.split("/cryptoKeyVersions/", 1)[0]
            algorithm = kms_algorithms.get(key_name)
            flag = classify_kms_algorithm(algorithm)
        else:
            flag = None
        records.append(
            {
                "name": _short_name(asset),
                "type": data.get("type"),
                "tier": data.get("tier"),
                "state": data.get("state"),
                "algorithm": algorithm,
                "cloudKmsKeyVersion": kms_version,
                "flag": flag,
            }
        )
    return sorted(records, key=lambda r: r["name"])


def build_inventory(assets: Sequence[dict[str, Any]]) -> dict[str, Any]:
    """Builds the full inventory from a list of Asset objects."""
    crypto_keys = parse_crypto_keys(assets)
    return {
        "crypto_keys": crypto_keys,
        "ssl_policies": parse_ssl_policies(assets),
        "vpn_tunnels": parse_vpn_tunnels(assets),
        "certificate_authorities": parse_certificate_authorities(
            assets, crypto_keys
        ),
    }


def _cell(value: Any) -> str:
    if value is None or value == "" or value == {} or value == []:
        return "-"
    if isinstance(value, dict):
        return " ".join(
            f"{k}={','.join(v) if isinstance(v, list) else v}"
            for k, v in sorted(value.items())
        )
    return str(value)


def _table(headers: Sequence[str], rows: Sequence[Sequence[str]]) -> str:
    widths = [
        max(len(h), *(len(r[i]) for r in rows)) for i, h in enumerate(headers)
    ]
    lines = [
        "  ".join(c.ljust(w) for c, w in zip(row, widths)).rstrip()
        for row in (headers, *rows)
    ]
    return "\n".join(lines)


def render_table(inventory: dict[str, Any]) -> str:
    """Renders the inventory as plain-text tables, one per section."""
    out = []
    flag_counts: dict[str, int] = {}
    for key, title, columns in _SECTIONS:
        records = inventory.get(key, [])
        out.append(f"{title} ({len(records)})")
        if records:
            headers = [c[0] for c in columns]
            rows = [[_cell(r.get(c[1])) for c in columns] for r in records]
            out.append(_table(headers, rows))
        else:
            out.append("  none found")
        out.append("")
        for r in records:
            if r.get("flag"):
                flag_counts[r["flag"]] = flag_counts.get(r["flag"], 0) + 1
    summary = ", ".join(f"{k}={v}" for k, v in sorted(flag_counts.items()))
    out.append(f"Flags: {summary or 'none'}")
    return "\n".join(out)


def _parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "List Cloud KMS keys, SSL policies, VPN tunnels, and CA Service "
            "CAs with their algorithms. Read-only."
        )
    )
    scope = parser.add_mutually_exclusive_group(required=True)
    scope.add_argument("--organization", metavar="ORG_ID")
    scope.add_argument("--folder", metavar="FOLDER_ID")
    scope.add_argument("--project", metavar="PROJECT_ID")
    parser.add_argument(
        "--billing-project",
        metavar="PROJECT_ID",
        help="Project to bill for Cloud Asset API quota.",
    )
    parser.add_argument("--format", choices=("table", "json"), default="table")
    return parser.parse_args(argv)


def main(
    argv: Sequence[str] | None = None, runner: Runner = subprocess.run
) -> int:
    """Runs the inventory and prints it. Returns the process exit code."""
    args = _parse_args(argv)
    for scope_flag in ("organization", "folder", "project"):
        scope_id = getattr(args, scope_flag)
        if scope_id:
            break
    cmd = build_command(scope_flag, scope_id, args.billing_project)
    try:
        assets = fetch_assets(cmd, runner)
    except InventoryError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    inventory = build_inventory(assets)
    if args.format == "json":
        payload = {"scope": {scope_flag: scope_id}, **inventory}
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        print(render_table(inventory))
    return 0


if __name__ == "__main__":
    sys.exit(main())
