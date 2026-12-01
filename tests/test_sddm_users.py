#!/usr/bin/env python3
"""SDDM user-scanning tests.

These exercise the same configuration precedence SDDM uses:
system defaults, then every file in /etc/sddm.conf.d, then /etc/sddm.conf.
No system files, SDDM daemon or display session are touched.
"""

import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "scripts" / "sddm" / "sddm-users.py"

SPEC = importlib.util.spec_from_file_location("sddm_users", HELPER)
sddm_users = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = sddm_users
SPEC.loader.exec_module(sddm_users)


PASSWD = """\
root:x:0:0:root:/root:/bin/bash
dmitriy:x:1000:1000:Dmitriy:/home/dmitriy:/usr/bin/fish
sddm:x:955:955:SDDM:/var/lib/sddm:/usr/bin/nologin
nobody:x:65534:65534:nobody:/:/usr/bin/nologin
d.rusnak:x:1354406175:1354406175::/home/d.rusnak:/bin/bash
edgeuser:x:60513:60513::/home/edgeuser:/bin/bash
"""


class Fixture:
    def __init__(self, tmp):
        self.root = Path(tmp)
        self.system = self.root / "system"
        self.conf = self.root / "conf"
        self.main = self.root / "sddm.conf"
        self.system.mkdir()
        self.conf.mkdir()
        self.main.write_text("")

    def write(self, directory, name, text):
        path = directory / name
        path.write_text(text)
        return path

    def defaults(self, minimum=1000, maximum=60513):
        return self.write(
            self.system,
            "default.conf",
            "[Users]\n"
            f"MinimumUid={minimum}\n"
            f"MaximumUid={maximum}\n"
            "HideUsers=\n"
            "HideShells=\n",
        )

    def load(self):
        return sddm_users.load_effective(
            system_dir=self.system,
            conf_dir=self.conf,
            main_conf=self.main,
        )

    def normalize(self, dry_run=False):
        return sddm_users.normalize(
            system_dir=self.system,
            conf_dir=self.conf,
            main_conf=self.main,
            dry_run=dry_run,
        )


class QtIntTests(unittest.TestCase):
    def test_signed_32_bit_wrap_matches_sddm(self):
        self.assertEqual(sddm_users.qt_int("4294967294"), -2)
        self.assertEqual(sddm_users.qt_int("4294967293"), -3)
        self.assertEqual(sddm_users.qt_int("2147483648"), -2147483648)
        self.assertEqual(sddm_users.qt_int("60513"), 60513)

    def test_non_numeric_is_zero(self):
        self.assertEqual(sddm_users.qt_int("not-a-number"), 0)
        self.assertEqual(sddm_users.qt_int(""), 0)

    def test_leading_plus_and_whitespace(self):
        self.assertEqual(sddm_users.qt_int(" +1000 "), 1000)


class EffectiveConfigTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.fx = Fixture(self.tmp.name)
        self.fx.defaults()

    def tearDown(self):
        self.tmp.cleanup()

    def test_all_files_are_loaded_in_sddm_order(self):
        self.fx.write(self.fx.conf, "a.conf", "[Users]\nMaximumUid=2000\n")
        self.fx.write(self.fx.conf, "b.conf", "[Users]\nMaximumUid=3000\n")
        self.fx.main.write_text("[Users]\nMaximumUid=4000\n")
        config = self.fx.load()
        self.assertEqual(config.maximum_uid, 4000)

    def test_backup_file_can_override_good_config(self):
        self.fx.write(self.fx.conf, "theme.conf", "[Users]\nMaximumUid=60513\n")
        self.fx.write(
            self.fx.conf,
            "theme.conf.bak-20260101",
            "[Users]\nMaximumUid=4294967294\n",
        )
        config = self.fx.load()
        self.assertEqual(config.maximum_uid, -2)
        self.assertFalse(config.valid)
        self.assertIn("MaximumUid", " ".join(config.problems))

    def test_invalid_value_is_not_used_as_fallback(self):
        self.fx.write(self.fx.conf, "theme.conf", "[Users]\nMaximumUid=4294967294\n")
        config = self.fx.load()
        self.assertEqual(config.fallback_maximum_uid, 60513)


class NormalizeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.fx = Fixture(self.tmp.name)
        self.fx.defaults()

    def tearDown(self):
        self.tmp.cleanup()

    def test_quarantines_backup_files_and_restores_good_config(self):
        self.fx.write(self.fx.conf, "theme.conf", "[Users]\nMaximumUid=60513\n")
        bad = self.fx.write(
            self.fx.conf,
            "theme.conf.bak-20260101",
            "[Users]\nMaximumUid=4294967294\n",
        )
        actions = self.fx.normalize()
        self.assertFalse(bad.exists())
        self.assertTrue((self.fx.conf / "disabled" / bad.name).exists())
        self.assertTrue(any("quarantined" in action for action in actions))
        self.assertEqual(self.fx.load().maximum_uid, 60513)

    def test_repairs_invalid_value_in_active_file(self):
        path = self.fx.write(
            self.fx.conf,
            "theme.conf",
            "[Users]\n# keep this comment\nMaximumUid=4294967294\n",
        )
        self.fx.normalize()
        text = path.read_text()
        self.assertIn("MaximumUid=60513", text)
        self.assertIn("# keep this comment", text)
        self.assertEqual(self.fx.load().maximum_uid, 60513)

    def test_does_not_touch_valid_config(self):
        path = self.fx.write(self.fx.conf, "theme.conf", "[Users]\nMaximumUid=4000\n")
        before = path.read_text()
        self.fx.normalize()
        self.assertEqual(path.read_text(), before)

    def test_dry_run_does_not_change_files(self):
        bad = self.fx.write(
            self.fx.conf,
            "theme.conf.bak-20260101",
            "[Users]\nMaximumUid=4294967294\n",
        )
        self.fx.normalize(dry_run=True)
        self.assertTrue(bad.exists())
        self.assertFalse((self.fx.conf / "disabled").exists())


class ListUsersTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.fx = Fixture(self.tmp.name)
        self.fx.defaults()
        self.passwd = self.fx.root / "passwd"
        self.passwd.write_text(PASSWD)

    def tearDown(self):
        self.tmp.cleanup()

    def names(self, show_all=False):
        return sddm_users.list_users(
            system_dir=self.fx.system,
            conf_dir=self.fx.conf,
            main_conf=self.fx.main,
            passwd_file=self.passwd,
            show_all=show_all,
        )

    def test_filters_by_uid_and_shell(self):
        self.assertEqual(self.names(), ["dmitriy", "edgeuser"])

    def test_hide_users_and_hide_shells(self):
        self.fx.write(
            self.fx.conf,
            "theme.conf",
            "[Users]\nHideUsers=dmitriy\nHideShells=/usr/bin/nologin\n",
        )
        self.assertEqual(self.names(), ["edgeuser"])

    def test_show_all_returns_every_non_root_account(self):
        names = self.names(show_all=True)
        self.assertIn("dmitriy", names)
        self.assertIn("sddm", names)
        self.assertIn("nobody", names)
        self.assertIn("d.rusnak", names)
        self.assertNotIn("root", names)

    def test_invalid_config_still_returns_safe_list(self):
        self.fx.write(self.fx.conf, "bad.conf", "[Users]\nMaximumUid=4294967294\n")
        self.assertEqual(self.names(), ["dmitriy", "edgeuser"])

    def test_minimum_uid_boundary_is_inclusive(self):
        self.fx.write(self.fx.conf, "theme.conf", "[Users]\nMinimumUid=1001\n")
        self.assertEqual(self.names(), ["edgeuser"])


if __name__ == "__main__":
    unittest.main()


from types import SimpleNamespace


class DoctorTests(unittest.TestCase):
    def test_reports_successful_ad_login(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            home = root / "home" / "d.rusnak"
            home.mkdir(parents=True)
            sssd = root / "sssd.conf"
            sssd.write_text(
                "[domain/example]\n"
                "id_provider = ad\n"
                "fallback_homedir = /home/%u\n"
            )
            pam = root / "system-login"
            pam.write_text("session required pam_mkhomedir.so skel=/etc/skel/ umask=0022\n")
            passwd_line = "d.rusnak:x:1354406175:1354406175::/home/d.rusnak:/bin/bash\n"

            def runner(command, **kwargs):
                if command == ["systemctl", "is-active", "sssd"]:
                    return SimpleNamespace(returncode=0, stdout="")
                if command[:2] == ["getent", "passwd"]:
                    return SimpleNamespace(returncode=0, stdout=passwd_line)
                return SimpleNamespace(returncode=1, stdout="")

            results = sddm_users.doctor(
                "d.rusnak",
                sssd_conf=sssd,
                pam_conf=pam,
                runner=runner,
            )
            self.assertTrue(all(ok for ok, _ in results))
            self.assertTrue(any("resolves through NSS" in message for _, message in results))

    def test_reports_missing_pam_mkhomedir(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sssd = root / "sssd.conf"
            sssd.write_text("id_provider = ad\n")
            pam = root / "system-login"
            pam.write_text("session required pam_unix.so\n")
            passwd_line = "d.rusnak:x:1354406175:1354406175::/home/d.rusnak:/bin/bash\n"

            def runner(command, **kwargs):
                if command == ["systemctl", "is-active", "sssd"]:
                    return SimpleNamespace(returncode=0, stdout="")
                if command[:2] == ["getent", "passwd"]:
                    return SimpleNamespace(returncode=0, stdout=passwd_line)
                return SimpleNamespace(returncode=1, stdout="")

            results = sddm_users.doctor(
                "d.rusnak",
                sssd_conf=sssd,
                pam_conf=pam,
                runner=runner,
            )
            self.assertFalse(all(ok for ok, _ in results))
            self.assertTrue(any("pam_mkhomedir" in message for _, message in results))
