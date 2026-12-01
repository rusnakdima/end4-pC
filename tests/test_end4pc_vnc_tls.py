#!/usr/bin/env python3
"""Offline tests for the end4pc-vnc TLS certificate generation."""

import importlib.machinery
import importlib.util
import argparse
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "optional/vnc/bin/end4pc-vnc"


class End4pcVncTlsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        env = {
            "HOME": self.tmp.name,
            "XDG_CONFIG_HOME": str(Path(self.tmp.name) / "config"),
            "XDG_RUNTIME_DIR": str(Path(self.tmp.name) / "runtime"),
            "USER": "dmitriy",
        }
        with patch.dict(os.environ, env):
            loader = importlib.machinery.SourceFileLoader("end4pc_vnc", str(SCRIPT))
            spec = importlib.util.spec_from_loader(loader.name, loader)
            self.mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(self.mod)

    def test_san_covers_every_detected_address_and_hostname(self):
        mod = self.mod
        detected = [
            {"address": "127.0.0.1", "kind": "loopback", "interface": "lo"},
            {"address": "192.168.71.86", "kind": "lan", "interface": "enp1s0"},
            {"address": "100.90.92.21", "kind": "tailscale", "interface": "tailscale0"},
        ]
        cfg = {
            "network": {
                "auth": True,
                "tls": True,
                "bindMode": "custom",
                "address": "10.12.91.180",
            }
        }
        commands = []

        def fake_run(cmd, **kwargs):
            commands.append(cmd)
            Path(cmd[cmd.index("-keyout") + 1]).write_text("key", encoding="utf-8")
            Path(cmd[cmd.index("-out") + 1]).write_text("cert", encoding="utf-8")
            return 0, "", ""

        with patch.object(mod, "detected_addresses", return_value=detected), \
             patch.object(mod.socket, "gethostname", return_value="archpc"), \
             patch.object(mod.socket, "getfqdn", return_value="archpc.tailcfcc7f.ts.net"), \
             patch.object(mod, "run", side_effect=fake_run):
            mod.ensure_tls(cfg)

        self.assertEqual(len(commands), 1)
        ext = commands[0][commands[0].index("-addext") + 1]
        self.assertTrue(ext.startswith("subjectAltName="))
        sans = set(ext.split("=", 1)[1].split(","))
        expected = {
            "DNS:localhost",
            "IP:127.0.0.1",
            "IP:::1",
            "IP:192.168.71.86",
            "IP:100.90.92.21",
            "IP:10.12.91.180",
            "DNS:archpc",
            "DNS:archpc.tailcfcc7f.ts.net",
        }
        self.assertTrue(expected.issubset(sans), f"missing SANs: {sorted(expected - sans)}")

    def test_certless_pam_config_uses_rsa_aes_and_apple_dh(self):
        """PAM without X509: Remmina gets Apple-DH, vncviewer gets RSA-AES."""
        mod = self.mod
        cfg = {
            "network": {
                "auth": True,
                "pam": True,
                "tls": False,
                "relaxEncryption": True,
                "username": "dmitriy",
            },
            "input": {"matchHostKeyboard": False},
        }
        Path(mod.RSA_KEY_FILE).parent.mkdir(parents=True, exist_ok=True)
        Path(mod.RSA_KEY_FILE).write_text("key", encoding="utf-8")
        mod.write_wayvnc_conf(cfg)

        lines = mod.WAYVNC_CONF.read_text(encoding="utf-8").splitlines()
        self.assertIn("enable_auth=true", lines)
        self.assertIn("enable_pam=true", lines)
        self.assertIn("username=dmitriy", lines)
        self.assertIn(f"rsa_private_key_file={mod.RSA_KEY_FILE}", lines)
        self.assertIn("relax_encryption=true", lines)
        self.assertFalse(
            any(
                line.startswith("certificate_file=")
                or line.startswith("private_key_file=")
                for line in lines
            ),
            "cert-free mode must not emit X509 cert/key lines",
        )

    def test_rsa_key_is_pkcs1_for_neatvnc(self):
        """neatvnc rejects OpenSSL 3's default PKCS#8 private key format."""
        mod = self.mod
        mod.ensure_rsa_key({"network": {"auth": True, "tls": False}})
        self.assertTrue(
            mod.RSA_KEY_FILE.read_text(encoding="utf-8").startswith(
                "-----BEGIN RSA PRIVATE KEY-----"
            )
        )

    def test_tls_config_still_emits_x509_files(self):
        mod = self.mod
        cfg = {
            "network": {
                "auth": True,
                "pam": False,
                "tls": True,
                "username": "dmitriy",
            },
            "input": {"matchHostKeyboard": False},
        }
        Path(mod.SECRET_FILE).parent.mkdir(parents=True, exist_ok=True)
        Path(mod.SECRET_FILE).write_text("secret", encoding="utf-8")
        mod.write_wayvnc_conf(cfg)

        lines = mod.WAYVNC_CONF.read_text(encoding="utf-8").splitlines()
        self.assertIn(f"certificate_file={mod.CERT_FILE}", lines)
        self.assertIn(f"private_key_file={mod.KEY_FILE}", lines)
        self.assertIn("password=secret", lines)
        self.assertFalse(any(line.startswith("rsa_private_key_file=") for line in lines))


    def test_listen_addresses_tailscale_mode(self):
        mod = self.mod
        cfg = {"network": {"bindMode": "tailscale"}}
        detected = [
            {"address": "127.0.0.1", "kind": "loopback", "interface": "lo"},
            {"address": "100.90.92.21", "kind": "tailscale", "interface": "tailscale0"},
        ]
        with patch.object(mod, "detected_addresses", return_value=detected):
            self.assertEqual(mod.listen_addresses(cfg), ["100.90.92.21"])

    def test_tailscale_cert_uses_tailscale_cert_command(self):
        mod = self.mod
        cfg = {"network": {"auth": True, "tls": True, "tailscaleCert": True}}
        commands = []

        def fake_run(cmd, **kwargs):
            commands.append(cmd)
            if "--cert-file" in cmd:
                Path(cmd[cmd.index("--cert-file") + 1]).write_text("cert", encoding="utf-8")
                Path(cmd[cmd.index("--key-file") + 1]).write_text("key", encoding="utf-8")
            elif cmd[:2] == ["tailscale", "status"]:
                return 0, json.dumps({"Self": {"DNSName": "archpc.tail.ts.net.", "Online": True}}), ""
            return 0, "", ""

        with patch.object(mod, "tailscale_dns_name", return_value="archpc.tail.ts.net"), \
             patch.object(mod, "run", side_effect=fake_run), \
             patch.object(mod.shutil, "which", return_value="/usr/bin/tailscale"):
            mod.ensure_tls(cfg)

        cert_cmds = [c for c in commands if c[:2] == ["tailscale", "cert"]]
        self.assertEqual(len(cert_cmds), 1)
        self.assertIn("--cert-file", cert_cmds[0])
        self.assertIn("archpc.tail.ts.net", cert_cmds[0])

    def test_backup_restore_roundtrip(self):
        mod = self.mod
        import shutil as _shutil
        cfg = mod.deep_merge(mod.DEFAULTS, {"network": {"auth": True, "tls": True, "bindMode": "auto", "port": 5900}})
        Path(mod.CONFIG_FILE).parent.mkdir(parents=True, exist_ok=True)
        mod.save_config(cfg)
        Path(mod.SECRET_FILE).parent.mkdir(parents=True, exist_ok=True)
        Path(mod.SECRET_FILE).write_text("secret", encoding="utf-8")
        # backup
        import io, contextlib
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = mod.cmd_backup(argparse.Namespace())
        self.assertEqual(rc, 0)
        backup_path = json.loads(buf.getvalue())["backup"]
        # mutate config
        mod.save_config({"version": 1, "network": {"auth": False, "port": 5999}})
        # restore
        buf2 = io.StringIO()
        with contextlib.redirect_stdout(buf2):
            rc2 = mod.cmd_restore(argparse.Namespace(path=backup_path))
        self.assertEqual(rc2, 0)
        restored = mod.load_config()
        self.assertTrue(restored["network"]["auth"])
        self.assertEqual(restored["network"]["port"], 5900)

    def test_doctor_runs(self):
        mod = self.mod
        # minimal smoke test: doctor should print JSON with an "ok" key
        with patch.object(mod, "service_state", return_value=(True, True, "active")), \
             patch.object(mod, "service_installed", return_value=True), \
             patch.object(mod, "listen_addresses", return_value=["127.0.0.1"]), \
             patch.object(mod, "tailscale_dns_name", return_value="archpc.tail.ts.net"), \
             patch.object(mod.shutil, "which", return_value="/usr/bin/x"), \
             patch.object(mod, "run", return_value=(0, "Status: inactive", "")):
            # ensure a valid config exists
            Path(mod.CONFIG_FILE).parent.mkdir(parents=True, exist_ok=True)
            mod.save_config({"version": 1, "network": {"auth": True, "tls": True, "bindMode": "auto", "port": 5900}})
            Path(mod.SECRET_FILE).parent.mkdir(parents=True, exist_ok=True)
            Path(mod.SECRET_FILE).write_text("secret", encoding="utf-8")
            import io, contextlib
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                rc = mod.cmd_doctor(argparse.Namespace())
            out = buf.getvalue()
            self.assertIn('"ok"', out)
            self.assertIn('"checks"', out)


if __name__ == "__main__":
    unittest.main()
