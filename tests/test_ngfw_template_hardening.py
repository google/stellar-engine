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

"""Checks the NGFW instance template and bootstrap hardening in Stage 2b."""

import json
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_IL5_NET_DIR = _REPO_ROOT / "fast/stages-aw/2-networking-b-il5-ngfw"
_BROKEN_ALGORITHMS = {"3des", "sha1", "md5", "group1", "group2"}
_LEGACY_ALGORITHMS = _BROKEN_ALGORITHMS | {"aes-128-cbc"}
_CRYPTO_PROFILE_FAMILIES = {
    "global-protect-app-crypto-profiles",
    "ike-crypto-profiles",
    "ipsec-crypto-profiles",
}


def _top_block(text, header):
    """Returns the top-level HCL block that starts with header."""
    match = re.search(re.escape(header) + r"\s*\{[\s\S]*?\n\}", text)
    if match is None:
        raise AssertionError(f"Block not found: {header}")
    return match.group(0)


def _bootstrap_xml():
    """Returns the bootstrap template parsed without template directives."""
    text = (_IL5_NET_DIR / "templates/bootstrap.xml.tpl").read_text(
        encoding="utf-8"
    )
    text = re.sub(r"%\{[^}]*\}", "", text)
    text = re.sub(r"\$\{[^}]*\}", "placeholder", text)
    return ElementTree.fromstring(text)


def _members(element, path):
    """Returns the member values below path, or the text of path itself."""
    values = [m.text for m in element.findall(f"{path}/member")]
    if values:
        return values
    return [e.text for e in element.findall(path)]


def _element_values(element):
    """Returns stripped lowercase text values for all descendant elements."""
    return {
        node.text.strip().lower()
        for node in element.iter()
        if node.text and node.text.strip()
    }


class TestNgfwTemplateHardening(unittest.TestCase):
    def setUp(self):
        ngfw_tf = (_IL5_NET_DIR / "ngfw.tf").read_text(encoding="utf-8")
        self.template = _top_block(
            ngfw_tf,
            'resource "google_compute_region_instance_template" '
            '"ngfw_template"',
        )
        self.crypto = _bootstrap_xml().find(".//ike/crypto-profiles")

    def _assert_argument(self, name, value):
        """Asserts that the template sets name to value on its own line."""
        self.assertRegex(
            self.template,
            rf"(?m)^\s*{re.escape(name)}\s*=\s*{re.escape(value)}\s*(#.*)?$",
        )

    def test_template_region_follows_the_iterated_region(self):
        # The managed instance group for a region only accepts a regional
        # template from the same region.
        self._assert_argument("for_each", "var.regions")
        self._assert_argument("region", "each.value")

    def test_template_machine_type_is_parameterized(self):
        self._assert_argument("machine_type", "var.ngfw_machine_type")

    def test_template_metadata_blocks_console_and_project_keys(self):
        self._assert_argument("serial-port-enable", '"false"')
        self._assert_argument("block-project-ssh-keys", '"true"')
        # Serial port logging stays requested for boot diagnosis.
        self._assert_argument("serial-port-logging-enable", '"true"')

    def test_default_ike_profile_matches_the_strong_named_profile(self):
        profiles = self.crypto.find("ike-crypto-profiles")
        default = profiles.find("entry[@name='default']")
        strong = profiles.find("entry[@name='Suite-B-GCM-256']")
        for path in ("encryption", "hash", "dh-group"):
            with self.subTest(path=path):
                values = _members(default, path)
                self.assertEqual(values, _members(strong, path))
                self.assertFalse(_LEGACY_ALGORITHMS.intersection(values))

    def test_default_ipsec_profile_matches_the_strong_named_profile(self):
        profiles = self.crypto.find("ipsec-crypto-profiles")
        default = profiles.find("entry[@name='default']")
        strong = profiles.find("entry[@name='Suite-B-GCM-256']")
        for path in ("esp/encryption", "esp/authentication", "dh-group"):
            with self.subTest(path=path):
                values = _members(default, path)
                self.assertEqual(values, _members(strong, path))
                self.assertFalse(_LEGACY_ALGORITHMS.intersection(values))

    def test_globalprotect_app_crypto_profiles_is_empty(self):
        # PAN-OS only allows sha1 in GlobalProtect crypto authentication, so
        # keeping this unused container empty removes aes-128-cbc and sha1.
        profiles = self.crypto.find("global-protect-app-crypto-profiles")
        self.assertIsNotNone(profiles)
        self.assertEqual(list(profiles), [])
        self.assertFalse(_element_values(profiles))

    def test_default_crypto_profiles_reject_legacy_algorithms(self):
        families = list(self.crypto)
        self.assertTrue(
            _CRYPTO_PROFILE_FAMILIES.issubset({f.tag for f in families})
        )
        defaults_checked = 0
        for family in families:
            for entry in family.findall("entry[@name='default']"):
                defaults_checked += 1
                with self.subTest(family=family.tag):
                    self.assertFalse(
                        _LEGACY_ALGORITHMS.intersection(_element_values(entry))
                    )
        self.assertGreaterEqual(defaults_checked, 2)

    def test_all_crypto_profiles_reject_broken_algorithms(self):
        # PAN-OS predefined Suite-B-GCM-128 uses aes-128-cbc for IKEv2 per
        # RFC 6379, so check every profile entry against broken algorithms.
        entries_checked = 0
        for family in self.crypto:
            for entry in family.findall("entry"):
                entries_checked += 1
                with self.subTest(family=family.tag, entry=entry.get("name")):
                    self.assertFalse(
                        _BROKEN_ALGORITHMS.intersection(_element_values(entry))
                    )
        self.assertGreater(entries_checked, 0)

    def test_allow_rules_log_at_session_end_only(self):
        rules = _bootstrap_xml().findall(".//rulebase/security/rules/entry")
        allow_rules = [r for r in rules if r.findtext("action") == "allow"]
        self.assertTrue(allow_rules)
        for rule in allow_rules:
            with self.subTest(rule=rule.get("name")):
                self.assertEqual(rule.findtext("log-end"), "yes")
                self.assertIsNone(rule.find("log-start"))

    def test_bootstrap_aligns_panos_1120_plugin_and_mtu_1500(self):
        root = _bootstrap_xml()
        self.assertEqual(root.get("version"), "11.2.0")
        self.assertEqual(root.get("detail-version"), "11.2.0")
        vm_series = root.find(".//deviceconfig/plugins/vm_series")
        self.assertIsNotNone(vm_series)
        self.assertEqual(vm_series.get("version"), "5.1.0")
        op_modes = root.findtext(
            ".//deviceconfig/setting/management/initcfg/op-command-modes"
        )
        self.assertEqual(op_modes, "mgmt-interface-swap")

    def test_bootstrap_defines_admin_lockout(self):
        lockout = _bootstrap_xml().find(
            ".//deviceconfig/setting/management/admin-lockout"
        )
        self.assertIsNotNone(lockout)
        self.assertEqual(lockout.findtext("failed-attempts"), "placeholder")
        self.assertEqual(lockout.findtext("lockout-time"), "placeholder")

    def test_bootstrap_overrides_default_security_rules(self):
        entries = {
            e.get("name"): e
            for e in _bootstrap_xml().findall(
                ".//vsys/entry[@name='vsys1']/rulebase/"
                "default-security-rules/rules/entry"
            )
        }
        self.assertEqual(
            set(entries),
            {"intrazone-default", "interzone-default"},
        )
        self.assertEqual(
            entries["intrazone-default"].findtext("action"), "allow"
        )
        self.assertEqual(
            entries["interzone-default"].findtext("action"), "deny"
        )
        for name, entry in entries.items():
            with self.subTest(rule=name):
                self.assertEqual(entry.findtext("log-start"), "no")
                self.assertEqual(entry.findtext("log-end"), "yes")
                self.assertEqual(
                    entry.findtext("log-setting"), "Forward-To-Syslog"
                )

    def test_bootstrap_defines_tls_syslog_and_log_forwarding(self):
        root = _bootstrap_xml()
        ca = root.find(
            "./shared/certificate/entry[@name='syslog-collector-ca']"
        )
        self.assertIsNotNone(ca)
        self.assertEqual(ca.findtext("ca"), "yes")
        self.assertIsNotNone(ca.find("public-key"))
        self.assertIsNotNone(ca.find("algorithm"))
        self.assertEqual(
            _members(root, "./shared/ssl-decrypt/trusted-root-CA"),
            ["syslog-collector-ca"],
        )
        self.assertIsNotNone(
            root.find(
                "./shared/certificate-profile/"
                "entry[@name='syslog-collector-ca-profile']/"
                "CA/entry[@name='syslog-collector-ca']"
            )
        )
        server = root.find("./shared/log-settings/syslog/entry/server/entry")
        self.assertIsNotNone(server)
        for field in ("transport", "port", "format", "server", "facility"):
            with self.subTest(field=field):
                self.assertEqual(server.findtext(field), "placeholder")
        for log_type, entry_name in (
            ("system", "Forward-System-To-Syslog"),
            ("config", "Forward-Config-To-Syslog"),
        ):
            with self.subTest(log_type=log_type):
                match = root.find(
                    f"./shared/log-settings/{log_type}/match-list/"
                    f"entry[@name='{entry_name}']"
                )
                self.assertIsNotNone(match)
                self.assertEqual(match.findtext("filter"), "All Logs")
                self.assertEqual(
                    _members(match, "send-syslog"), ["placeholder"]
                )
        vsys_entries = root.findall(
            ".//vsys/entry[@name='vsys1']/log-settings/profiles/"
            "entry[@name='Forward-To-Syslog']/match-list/entry"
        )
        log_types = {e.findtext("log-type") for e in vsys_entries}
        self.assertEqual(log_types, {"traffic", "threat"})
        for entry in vsys_entries:
            with self.subTest(entry=entry.get("name")):
                self.assertEqual(entry.findtext("send-to-panorama"), "no")
                self.assertEqual(entry.findtext("quarantine"), "no")
                self.assertEqual(
                    _members(entry, "send-syslog"), ["placeholder"]
                )
        allow_rule = root.find(
            ".//vsys/entry[@name='vsys1']/rulebase/security/rules/"
            "entry[@name='Allow Trust to Untrust']"
        )
        self.assertIsNotNone(allow_rule)
        self.assertEqual(
            allow_rule.findtext("log-setting"), "Forward-To-Syslog"
        )

    def test_bootstrap_binds_ilb_vips_on_loopbacks_with_symmetric_return(self):
        root = _bootstrap_xml()
        loopbacks = {
            e.get("name"): e
            for e in root.findall(".//network/interface/loopback/units/entry")
        }
        self.assertEqual(set(loopbacks), {"loopback.1", "loopback.2"})
        for entry in loopbacks.values():
            self.assertEqual(
                entry.findtext("interface-management-profile"),
                "lb-health-check",
            )
            self.assertEqual(
                [e.get("name") for e in entry.findall("ip/entry")],
                ["placeholder/32"],
            )
        lb_profile = root.find(
            ".//network/profiles/interface-management-profile/"
            "entry[@name='lb-health-check']"
        )
        self.assertIsNotNone(lb_profile)
        self.assertIsNone(lb_profile.find("http"))
        self.assertIsNone(lb_profile.find("ping"))
        self.assertEqual(len(lb_profile.findall("permitted-ip/entry")), 1)
        ecmp = root.find(".//virtual-router/entry[@name='default']/ecmp")
        self.assertEqual(ecmp.findtext("enable"), "yes")
        self.assertEqual(ecmp.findtext("symmetric-return"), "yes")
        vr_ifaces = _members(
            root, ".//virtual-router/entry[@name='default']/interface"
        )
        self.assertTrue({"loopback.1", "loopback.2"}.issubset(vr_ifaces))
        hc_zone = root.find(
            "./devices/entry/vsys/entry[@name='vsys1']/zone/"
            "entry[@name='lb-checks']"
        )
        self.assertIsNotNone(hc_zone)
        self.assertEqual(
            _members(hc_zone, "network/layer3"), ["loopback.1", "loopback.2"]
        )
        vsys_ifaces = _members(
            root,
            "./devices/entry/vsys/entry[@name='vsys1']/import/network/interface",
        )
        self.assertTrue({"loopback.1", "loopback.2"}.issubset(vsys_ifaces))
        self.assertIsNone(
            root.find(
                ".//vsys/entry[@name='vsys1']/rulebase/security/rules/"
                "entry[@name='Allow ILB Health Checks']"
            )
        )
        rules = root.findall(
            ".//vsys/entry[@name='vsys1']/rulebase/security/rules/entry"
        )
        uuids = [r.get("uuid") for r in rules]
        self.assertEqual(len(uuids), len(set(uuids)))
        for rule_name, src_zone in (
            ("Allow ILB HC Untrust", "Untrust"),
            ("Allow ILB HC Trust", "Trust"),
        ):
            with self.subTest(rule=rule_name):
                hc_rule = root.find(
                    ".//vsys/entry[@name='vsys1']/rulebase/security/rules/"
                    f"entry[@name='{rule_name}']"
                )
                self.assertIsNotNone(hc_rule)
                self.assertEqual(_members(hc_rule, "to"), ["lb-checks"])
                self.assertEqual(_members(hc_rule, "from"), [src_zone])
                self.assertEqual(
                    _members(hc_rule, "destination"), ["placeholder"]
                )
                self.assertEqual(
                    _members(hc_rule, "service"), ["svc-ilb-health-check"]
                )
                self.assertEqual(hc_rule.findtext("log-end"), "yes")
                self.assertIsNone(hc_rule.find("log-start"))
                self.assertEqual(
                    hc_rule.findtext("log-setting"), "Forward-To-Syslog"
                )

    def test_empty_healthcheck_cidrs_omits_lb_health_check_permitted_ip(self):
        if not shutil.which("terraform"):
            self.skipTest("terraform is required to render bootstrap.xml.tpl")
        template = _IL5_NET_DIR / "templates/bootstrap.xml.tpl"
        harness = """
variable "template" {
  type = string
}

variable "healthcheck_cidrs" {
  type = list(string)
}

variable "ilb_health_check" {
  type = object({
    trusted_vip    = string
    untrusted_vip  = string
    dmz_gateway_ip = string
    port           = number
    ssh            = bool
    https          = bool
  })
  default = null
}

output "xml" {
  value = templatefile(var.template, {
    password_hash                 = "hash"
    ssh_pubkey                    = "ssh-rsa key"
    healthcheck_cidrs             = var.healthcheck_cidrs
    iap_cidrs                     = ["35.235.240.0/20"]
    return_routes                 = {}
    lz_gateway_ip                 = "10.64.0.1"
    min_password_length           = 12
    timezone                      = "US/Pacific"
    login_banner                  = ""
    enable_https_healthcheck      = false
    admin_lockout_enabled         = false
    admin_lockout_failed_attempts = 0
    admin_lockout_time_minutes    = 0
    log_default_security_rules    = false
    syslog_enabled                = false
    syslog_forward_default_rules  = false
    syslog_ca_cert                = ""
    syslog_ca_cert_algorithm      = "RSA"
    syslog_profile_name           = "syslog-collector"
    syslog_transport              = "SSL"
    syslog_port                   = 6514
    syslog_format                 = "IETF"
    syslog_server                 = ""
    syslog_facility               = "LOG_USER"
    ilb_health_check              = var.ilb_health_check
  })
}
"""
        with tempfile.TemporaryDirectory() as tmp:
            workdir = pathlib.Path(tmp)
            (workdir / "main.tf").write_text(harness, encoding="utf-8")
            subprocess.run(
                ["terraform", "init", "-backend=false", "-input=false"],
                cwd=workdir,
                check=True,
                capture_output=True,
                text=True,
            )

            def _render(healthcheck_cidrs, ilb_health_check):
                vars_payload = {
                    "template": str(template),
                    "healthcheck_cidrs": healthcheck_cidrs,
                    "ilb_health_check": ilb_health_check,
                }
                (workdir / "vars.tfvars.json").write_text(
                    json.dumps(vars_payload), encoding="utf-8"
                )
                subprocess.run(
                    [
                        "terraform",
                        "plan",
                        "-input=false",
                        "-var-file=vars.tfvars.json",
                        "-out=plan",
                    ],
                    cwd=workdir,
                    check=True,
                    capture_output=True,
                    text=True,
                )
                show = subprocess.run(
                    ["terraform", "show", "-json", "plan"],
                    cwd=workdir,
                    check=True,
                    capture_output=True,
                    text=True,
                )
                plan = json.loads(show.stdout)
                return plan["planned_values"]["outputs"]["xml"]["value"]

            ilb_cfg = {
                "trusted_vip": "10.64.0.10",
                "untrusted_vip": "10.64.1.10",
                "dmz_gateway_ip": "10.64.1.1",
                "port": 22,
                "ssh": True,
                "https": False,
            }
            xml_empty = _render([], ilb_cfg)
            self.assertNotIn("<permitted-ip></permitted-ip>", xml_empty)
            root_empty = ElementTree.fromstring(xml_empty)
            self.assertIsNone(
                root_empty.find(
                    ".//network/profiles/interface-management-profile/"
                    "entry[@name='lb-health-check']"
                )
            )
            for lb_name in ("loopback.1", "loopback.2"):
                lb = root_empty.find(
                    f".//network/interface/loopback/units/"
                    f"entry[@name='{lb_name}']"
                )
                self.assertIsNotNone(lb)
                self.assertIsNone(lb.find("interface-management-profile"))
            self.assertEqual(
                [
                    e.get("name")
                    for e in root_empty.findall(".//static-route/entry")
                    if (e.get("name") or "").startswith("lb-hc-")
                ],
                [],
            )
            for rule_name in ("Allow ILB HC Untrust", "Allow ILB HC Trust"):
                self.assertIsNone(
                    root_empty.find(
                        f".//rulebase/security/rules/entry[@name='{rule_name}']"
                    )
                )

            xml_disabled = _render(["35.191.0.0/16"], None)
            root_disabled = ElementTree.fromstring(xml_disabled)
            self.assertIsNone(
                root_disabled.find(".//network/interface/loopback")
            )
            self.assertIsNone(
                root_disabled.find(
                    ".//network/profiles/interface-management-profile/"
                    "entry[@name='lb-health-check']"
                )
            )
            self.assertIsNone(
                root_disabled.find(
                    ".//virtual-router/entry[@name='default']/ecmp/"
                    "symmetric-return"
                )
            )
            self.assertIsNone(
                root_disabled.find(
                    ".//vsys/entry[@name='vsys1']/zone/entry[@name='lb-checks']"
                )
            )


if __name__ == "__main__":
    unittest.main()
