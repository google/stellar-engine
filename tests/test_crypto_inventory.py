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
"""Unit tests for tools/crypto_inventory.py."""

import contextlib
import io
import json
import pathlib
import subprocess
import unittest
from unittest import mock

import crypto_inventory

_FIXTURE = (
    pathlib.Path(__file__).resolve().parent
    / "fixtures"
    / "crypto_inventory"
    / "asset_list.json"
)
_KEY_PREFIX = "projects/my-project/locations/us-east4/keyRings/my-keyring"
_CA_PREFIX = "projects/my-project/locations/us-east4/caPools/my-pool"


def _load_fixture() -> str:
    return _FIXTURE.read_text()


def _runner(stdout="", returncode=0, stderr=""):
    """Returns a mock subprocess.run that never executes anything."""
    return mock.Mock(
        return_value=subprocess.CompletedProcess(
            args=[], returncode=returncode, stdout=stdout, stderr=stderr
        )
    )


def _run_main(argv, runner):
    stdout = io.StringIO()
    stderr = io.StringIO()
    with (
        contextlib.redirect_stdout(stdout),
        contextlib.redirect_stderr(stderr),
    ):
        rc = crypto_inventory.main(argv, runner)
    return rc, stdout.getvalue(), stderr.getvalue()


def _by_name(records):
    return {r["name"].rsplit("/", 1)[-1]: r for r in records}


class TestBuildCommand(unittest.TestCase):
    def test_organization_scope_is_read_only_asset_list(self):
        cmd = crypto_inventory.build_command("organization", "345678901234")
        self.assertEqual(cmd[:3], ["gcloud", "asset", "list"])
        self.assertIn("--organization=345678901234", cmd)
        self.assertIn("--content-type=resource", cmd)
        self.assertIn("--format=json", cmd)
        self.assertIn(
            "--asset-types=cloudkms.googleapis.com/CryptoKey,"
            "compute.googleapis.com/SslPolicy,"
            "compute.googleapis.com/VpnTunnel,"
            "privateca.googleapis.com/CertificateAuthority",
            cmd,
        )
        self.assertFalse(any(a.startswith("--billing-project") for a in cmd))

    def test_billing_project_is_passed_through(self):
        cmd = crypto_inventory.build_command(
            "folder", "234567890123", "my-project"
        )
        self.assertIn("--folder=234567890123", cmd)
        self.assertIn("--billing-project=my-project", cmd)


class TestClassifyKmsAlgorithm(unittest.TestCase):
    def test_post_quantum_algorithms(self):
        for alg in (
            "ML_KEM_768",
            "ML_KEM_1024",
            "KEM_XWING",
            "PQ_SIGN_ML_DSA_65",
            "PQ_SIGN_SLH_DSA_SHA2_128S",
            "PQ_SIGN_ML_DSA_87_EXTERNAL_MU",
        ):
            with self.subTest(alg=alg):
                self.assertEqual(
                    crypto_inventory.classify_kms_algorithm(alg),
                    crypto_inventory.FLAG_POST_QUANTUM,
                )

    def test_classical_asymmetric_algorithms(self):
        for alg in (
            "RSA_SIGN_PSS_3072_SHA256",
            "RSA_DECRYPT_OAEP_4096_SHA256",
            "EC_SIGN_P384_SHA384",
            "EC_SIGN_ED25519",
            "KEM_ECDH_P256",
        ):
            with self.subTest(alg=alg):
                self.assertEqual(
                    crypto_inventory.classify_kms_algorithm(alg),
                    crypto_inventory.FLAG_CLASSICAL_ASYMMETRIC,
                )

    def test_symmetric_and_missing_are_not_flagged(self):
        for alg in (
            "GOOGLE_SYMMETRIC_ENCRYPTION",
            "AES_256_GCM",
            "HMAC_SHA256",
            "EXTERNAL_SYMMETRIC_ENCRYPTION",
            None,
            "",
        ):
            with self.subTest(alg=alg):
                self.assertIsNone(crypto_inventory.classify_kms_algorithm(alg))


class TestParseFixture(unittest.TestCase):
    def setUp(self):
        self.assets = json.loads(_load_fixture())
        self.inventory = crypto_inventory.build_inventory(self.assets)

    def test_crypto_keys(self):
        keys = _by_name(self.inventory["crypto_keys"])
        self.assertEqual(len(keys), 6)
        self.assertEqual(
            keys["storage-cmek"],
            {
                "name": f"{_KEY_PREFIX}/cryptoKeys/storage-cmek",
                "purpose": "ENCRYPT_DECRYPT",
                "algorithm": "GOOGLE_SYMMETRIC_ENCRYPTION",
                "protectionLevel": "HSM",
                "rotationPeriod": "7776000s",
                "flag": None,
            },
        )
        self.assertEqual(keys["kem-ml-kem-768"]["purpose"], "KEY_ENCAPSULATION")
        self.assertEqual(keys["kem-ml-kem-768"]["protectionLevel"], "SOFTWARE")
        for name in ("kem-ml-kem-768", "kem-xwing", "sign-ml-dsa-65"):
            self.assertEqual(
                keys[name]["flag"], crypto_inventory.FLAG_POST_QUANTUM
            )
        for name in ("ca-sign-p384", "decrypt-rsa-3072"):
            self.assertEqual(
                keys[name]["flag"], crypto_inventory.FLAG_CLASSICAL_ASYMMETRIC
            )
        self.assertIsNone(keys["kem-xwing"]["rotationPeriod"])

    def test_ssl_policies_global_and_regional(self):
        policies = _by_name(self.inventory["ssl_policies"])
        self.assertEqual(len(policies), 3)
        deferred = policies["modern-pq-deferred"]
        self.assertEqual(deferred["region"], "us-east4")
        self.assertEqual(deferred["profile"], "MODERN")
        self.assertEqual(deferred["minTlsVersion"], "TLS_1_2")
        self.assertEqual(deferred["postQuantumKeyExchange"], "DEFERRED")
        self.assertEqual(
            deferred["flag"], crypto_inventory.FLAG_PQ_KEX_DEFERRED
        )
        enabled = policies["restricted-pq-enabled"]
        self.assertIsNone(enabled["region"])
        self.assertEqual(enabled["postQuantumKeyExchange"], "ENABLED")
        self.assertIsNone(enabled["flag"])
        unset = policies["fips-default"]
        self.assertEqual(unset["profile"], "FIPS_202205")
        self.assertIsNone(unset["postQuantumKeyExchange"])
        self.assertIsNone(unset["flag"])

    def test_vpn_tunnels(self):
        tunnels = _by_name(self.inventory["vpn_tunnels"])
        self.assertEqual(len(tunnels), 2)
        custom = tunnels["ha-vpn-tunnel-0"]
        self.assertEqual(custom["ikeVersion"], 2)
        self.assertEqual(custom["phase1"]["dh"], ["Group-20"])
        self.assertEqual(custom["phase1"]["encryption"], ["AES-GCM-16-256"])
        self.assertEqual(custom["phase2"]["pfs"], ["Group-20"])
        default = tunnels["ha-vpn-tunnel-1"]
        self.assertIsNone(default["phase1"])
        self.assertIsNone(default["phase2"])
        for tunnel in tunnels.values():
            self.assertEqual(
                tunnel["flag"], crypto_inventory.FLAG_CLASSICAL_KEX
            )

    def test_certificate_authorities(self):
        cas = _by_name(self.inventory["certificate_authorities"])
        self.assertEqual(len(cas), 3)
        root = cas["root-ca"]
        self.assertEqual(
            root["name"], f"{_CA_PREFIX}/certificateAuthorities/root-ca"
        )
        self.assertEqual(root["type"], "SELF_SIGNED")
        self.assertEqual(root["algorithm"], "RSA_PKCS1_4096_SHA256")
        self.assertIsNone(root["cloudKmsKeyVersion"])
        self.assertEqual(
            root["flag"], crypto_inventory.FLAG_CLASSICAL_ASYMMETRIC
        )
        # Algorithm resolved from the in-scope Cloud KMS key.
        cmek = cas["sub-ca-cmek"]
        self.assertEqual(cmek["algorithm"], "EC_SIGN_P384_SHA384")
        self.assertEqual(
            cmek["flag"], crypto_inventory.FLAG_CLASSICAL_ASYMMETRIC
        )
        # Key outside the inventory scope stays unresolved.
        external = cas["sub-ca-external-key"]
        self.assertIsNone(external["algorithm"])
        self.assertIsNone(external["flag"])
        self.assertTrue(
            external["cloudKmsKeyVersion"].startswith("projects/other-project/")
        )

    def test_ignores_unrequested_asset_types(self):
        assets = self.assets + [
            {
                "assetType": "storage.googleapis.com/Bucket",
                "name": "//storage.googleapis.com/test-bucket",
                "resource": {"data": {"name": "test-bucket"}},
            }
        ]
        inventory = crypto_inventory.build_inventory(assets)
        self.assertEqual(inventory, self.inventory)

    def test_empty_inventory(self):
        inventory = crypto_inventory.build_inventory([])
        self.assertEqual(
            inventory,
            {
                "crypto_keys": [],
                "ssl_policies": [],
                "vpn_tunnels": [],
                "certificate_authorities": [],
            },
        )
        table = crypto_inventory.render_table(inventory)
        self.assertIn("Cloud KMS crypto keys (0)", table)
        self.assertIn("Flags: none", table)


class TestFetchAssets(unittest.TestCase):
    def test_gcloud_failure_raises(self):
        runner = _runner(returncode=1, stderr="PERMISSION_DENIED")
        with self.assertRaisesRegex(
            crypto_inventory.InventoryError, "PERMISSION_DENIED"
        ):
            crypto_inventory.fetch_assets(["gcloud"], runner)

    def test_missing_gcloud_raises(self):
        runner = mock.Mock(side_effect=FileNotFoundError("gcloud"))
        with self.assertRaisesRegex(
            crypto_inventory.InventoryError, "not installed"
        ):
            crypto_inventory.fetch_assets(["gcloud"], runner)

    def test_invalid_json_raises(self):
        with self.assertRaisesRegex(
            crypto_inventory.InventoryError, "cannot parse"
        ):
            crypto_inventory.fetch_assets(["gcloud"], _runner(stdout="{"))

    def test_non_list_json_raises(self):
        with self.assertRaisesRegex(
            crypto_inventory.InventoryError, "not a JSON list"
        ):
            crypto_inventory.fetch_assets(["gcloud"], _runner(stdout="{}"))

    def test_empty_output_is_empty_list(self):
        self.assertEqual(
            crypto_inventory.fetch_assets(["gcloud"], _runner(stdout="")), []
        )


class TestMain(unittest.TestCase):
    def test_table_output(self):
        runner = _runner(stdout=_load_fixture())
        rc, out, err = _run_main(["--organization", "345678901234"], runner)
        self.assertEqual(rc, 0, err)
        runner.assert_called_once()
        cmd = runner.call_args.args[0]
        self.assertIn("--organization=345678901234", cmd)
        self.assertIn("Cloud KMS crypto keys (6)", out)
        self.assertIn("SSL policies (3)", out)
        self.assertIn("VPN tunnels (2)", out)
        self.assertIn("Certificate Authority Service CAs (3)", out)
        self.assertIn("PQ_KEX_DEFERRED", out)
        self.assertIn(
            "dh=Group-20 encryption=AES-GCM-16-256 prf=PRF-HMAC-SHA2-384", out
        )
        self.assertIn(
            "Flags: CLASSICAL_ASYMMETRIC=4, CLASSICAL_KEX=2, "
            "POST_QUANTUM=3, PQ_KEX_DEFERRED=1",
            out,
        )

    def test_json_output(self):
        runner = _runner(stdout=_load_fixture())
        rc, out, _ = _run_main(
            [
                "--folder",
                "234567890123",
                "--billing-project",
                "my-project",
                "--format",
                "json",
            ],
            runner,
        )
        self.assertEqual(rc, 0)
        cmd = runner.call_args.args[0]
        self.assertIn("--folder=234567890123", cmd)
        self.assertIn("--billing-project=my-project", cmd)
        payload = json.loads(out)
        self.assertEqual(payload["scope"], {"folder": "234567890123"})
        self.assertEqual(
            set(payload),
            {
                "scope",
                "crypto_keys",
                "ssl_policies",
                "vpn_tunnels",
                "certificate_authorities",
            },
        )
        self.assertEqual(len(payload["crypto_keys"]), 6)

    def test_project_scope(self):
        runner = _runner(stdout="[]")
        rc, _, _ = _run_main(["--project", "my-project"], runner)
        self.assertEqual(rc, 0)
        self.assertIn("--project=my-project", runner.call_args.args[0])

    def test_gcloud_error_exits_2(self):
        runner = _runner(returncode=1, stderr="PERMISSION_DENIED")
        rc, out, err = _run_main(["--organization", "345678901234"], runner)
        self.assertEqual(rc, 2)
        self.assertEqual(out, "")
        self.assertIn("PERMISSION_DENIED", err)

    def test_scope_is_required_and_exclusive(self):
        runner = _runner(stdout="[]")
        for argv in (
            [],
            ["--organization", "345678901234", "--folder", "234567890123"],
        ):
            with self.subTest(argv=argv):
                with (
                    self.assertRaises(SystemExit) as ctx,
                    contextlib.redirect_stderr(io.StringIO()),
                ):
                    crypto_inventory.main(argv, runner)
                self.assertEqual(ctx.exception.code, 2)
        runner.assert_not_called()


if __name__ == "__main__":
    unittest.main()
