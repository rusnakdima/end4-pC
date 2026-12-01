#!/usr/bin/env python3
"""Read, validate and repair SDDM's [Users] configuration.

SDDM loads every regular file in its system config directory, then every
regular file in /etc/sddm.conf.d, then /etc/sddm.conf last.  It does not filter
for *.conf, so editor backups are live configuration.  It also parses
MinimumUid/MaximumUid as signed 32-bit integers, so an overflowing value such
as 4294967294 becomes -2 and hides every account.

This helper is shared by the installer (normalize) and the lock-screen user
picker (list) so both see exactly the same accounts.
"""

from __future__ import annotations

import argparse
import json
import locale
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

SYSTEM_DIR = "/usr/lib/sddm/sddm.conf.d"
CONF_DIR = "/etc/sddm.conf.d"
MAIN_CONF = "/etc/sddm.conf"
LOGIN_DEFS = "/etc/login.defs"

DEFAULT_UID_MIN = 1000
DEFAULT_UID_MAX = 65000
INT_MIN = -(2**31)
INT_MAX = 2**31 - 1

BACKUP_SUFFIXES = (
    ".bak",
    ".backup",
    ".old",
    ".orig",
    ".save",
    ".saved",
    ".swp",
    ".tmp",
    ".pacnew",
    ".pacsave",
    ".rpmnew",
    ".rpmsave",
    ".dpkg-old",
    ".dpkg-dist",
    ".dpkg-new",
    ".ucf-old",
    ".ucf-dist",
    ".disabled",
)

ASSIGN_RE = re.compile(r"^\s*([A-Za-z0-9_.-]+)\s*=\s*(.*?)\s*$")
INT_RE = re.compile(r"^\s*([+-]?\d+)")


@dataclass
class Assignment:
    key: str
    raw: str
    value: int
    path: Path
    line: int


@dataclass
class EffectiveConfig:
    minimum_uid: int
    maximum_uid: int
    hide_users: list[str] = field(default_factory=list)
    hide_shells: list[str] = field(default_factory=list)
    fallback_minimum_uid: int = DEFAULT_UID_MIN
    fallback_maximum_uid: int = DEFAULT_UID_MAX
    problems: list[str] = field(default_factory=list)
    assignments: dict[str, Assignment] = field(default_factory=dict)

    @property
    def valid(self) -> bool:
        return not self.problems


def qt_int(text: str) -> int:
    """Parse an int the way QTextStream >> int does for SDDM's config."""
    match = INT_RE.match(text)
    if not match:
        return 0
    value = int(match.group(1))
    value &= 0xFFFFFFFF
    if value >= 2**31:
        value -= 2**32
    return value


def csv_list(text: str) -> list[str]:
    return [item.strip() for item in text.split(",") if item.strip()]


def _read_login_defs(path: Path) -> tuple[int, int]:
    minimum, maximum = DEFAULT_UID_MIN, DEFAULT_UID_MAX
    try:
        for line in path.read_text(errors="replace").splitlines():
            line = line.split("#", 1)[0].strip()
            parts = line.split()
            if len(parts) < 2:
                continue
            if parts[0] == "UID_MIN":
                try:
                    minimum = int(parts[1])
                except ValueError:
                    pass
            elif parts[0] == "UID_MAX":
                try:
                    maximum = int(parts[1])
                except ValueError:
                    pass
    except OSError:
        pass
    return minimum, maximum


def _dir_files(directory: Path) -> list[Path]:
    """Return the files SDDM reads: regular entries, not hidden, locale order."""
    if not directory.is_dir():
        return []
    names = []
    try:
        for entry in os.scandir(directory):
            if entry.name.startswith("."):
                continue
            if not entry.is_file():
                continue
            names.append(entry.name)
    except OSError:
        return []
    try:
        locale.setlocale(locale.LC_COLLATE, "")
    except locale.Error:
        pass
    names.sort(key=locale.strxfrm)
    return [directory / name for name in names]


def _config_files(system_dir: Path, conf_dir: Path, main_conf: Path) -> list[Path]:
    return _dir_files(system_dir) + _dir_files(conf_dir) + ([main_conf] if main_conf.is_file() else [])


def _raw_int(text: str) -> int | None:
    match = INT_RE.match(text)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def load_effective(
    system_dir: Path = Path(SYSTEM_DIR),
    conf_dir: Path = Path(CONF_DIR),
    main_conf: Path = Path(MAIN_CONF),
    login_defs: Path = Path(LOGIN_DEFS),
) -> EffectiveConfig:
    minimum, maximum = _read_login_defs(login_defs)
    default_minimum, default_maximum = minimum, maximum
    hide_users: list[str] = []
    hide_shells: list[str] = []
    problems: list[str] = []
    assignments: dict[str, Assignment] = {}
    last_valid_minimum: int | None = None
    last_valid_maximum: int | None = None
    section = ""

    for path in _config_files(system_dir, conf_dir, main_conf):
        try:
            lines = path.read_text(errors="replace").splitlines()
        except OSError:
            continue
        for line_number, line in enumerate(lines, start=1):
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            if line.startswith("[") and line.endswith("]"):
                section = line[1:-1].strip()
                continue
            if section != "Users":
                continue
            match = ASSIGN_RE.match(line)
            if not match:
                continue
            key, raw = match.group(1), match.group(2)
            if key not in ("MinimumUid", "MaximumUid", "HideUsers", "HideShells"):
                continue
            if key == "HideUsers":
                hide_users = csv_list(raw)
                continue
            if key == "HideShells":
                hide_shells = csv_list(raw)
                continue
            value = qt_int(raw)
            raw_value = _raw_int(raw)
            assignment = Assignment(key, raw, value, path, line_number)
            assignments[key] = assignment
            if key == "MinimumUid":
                minimum = value
            else:
                maximum = value
            if raw_value is None or raw_value < INT_MIN or raw_value > INT_MAX:
                problems.append(
                    f"{path}:{line_number}: {key}={raw} overflows SDDM's signed 32-bit integer"
                )
                continue
            if value < 0:
                problems.append(f"{path}:{line_number}: {key}={raw} is negative after SDDM parses it")
                continue
            if key == "MinimumUid":
                last_valid_minimum = value
            elif value == 0:
                problems.append(f"{path}:{line_number}: MaximumUid={raw} leaves no room for users")
                continue
            else:
                last_valid_maximum = value
    if maximum < minimum:
        problems.append(f"MaximumUid={maximum} is lower than MinimumUid={minimum}")
    fallback_minimum = last_valid_minimum if last_valid_minimum is not None else default_minimum
    fallback_maximum = last_valid_maximum if last_valid_maximum is not None else default_maximum
    if fallback_maximum < fallback_minimum:
        fallback_maximum = max(default_maximum, fallback_minimum)
    return EffectiveConfig(
        minimum_uid=minimum,
        maximum_uid=maximum,
        hide_users=hide_users,
        hide_shells=hide_shells,
        fallback_minimum_uid=fallback_minimum,
        fallback_maximum_uid=fallback_maximum,
        problems=problems,
        assignments=assignments,
    )


def _rewrite_user_value(path: Path, key: str, value: int, dry_run: bool) -> bool:
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return False
    had_newline = text.endswith("\n")
    lines = text.splitlines()
    section = ""
    changed = False
    out: list[str] = []
    for line in lines:
        code, sep, comment = line.partition("#")
        stripped = code.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1].strip()
            out.append(line)
            continue
        match = ASSIGN_RE.match(code)
        if section == "Users" and match and match.group(1) == key:
            indent = code[: len(code) - len(code.lstrip())]
            line = f"{indent}{key}={value}"
            if sep:
                line += " #" + comment
            changed = True
        out.append(line)
    if not changed or dry_run:
        return changed
    stat = path.stat()
    fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=path.name + ".")
    try:
        with os.fdopen(fd, "w") as handle:
            handle.write("\n".join(out) + ("\n" if had_newline else ""))
        os.chmod(temporary, stat.st_mode & 0o7777)
        try:
            os.chown(temporary, stat.st_uid, stat.st_gid)
        except PermissionError:
            pass
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise
    return True


def is_backup_name(name: str) -> bool:
    if name.startswith("."):
        return False
    if name.endswith("~"):
        return True
    lowered = name.lower()
    if any(suffix in lowered for suffix in BACKUP_SUFFIXES):
        return True
    return ".conf." in lowered and not lowered.endswith(".conf")


def quarantine_backups(conf_dir: Path, dry_run: bool) -> list[str]:
    actions: list[str] = []
    if not conf_dir.is_dir():
        return actions
    disabled = conf_dir / "disabled"
    for path in _dir_files(conf_dir):
        if not is_backup_name(path.name):
            continue
        target = disabled / path.name
        counter = 1
        while target.exists():
            target = disabled / f"{path.name}.{counter}"
            counter += 1
        actions.append(f"quarantined {path} -> {target}")
        if dry_run:
            continue
        disabled.mkdir(parents=True, exist_ok=True)
        os.chmod(disabled, 0o755)
        shutil.move(str(path), str(target))
    return actions


def _write_override(conf_dir: Path, minimum: int, maximum: int, dry_run: bool) -> str:
    path = conf_dir / "zz-end4pc-users.conf"
    text = (
        "# Written by end4-pC: SDDM was reading invalid [Users] values.\n"
        "[Users]\n"
        f"MinimumUid={minimum}\n"
        f"MaximumUid={maximum}\n"
    )
    if not dry_run:
        conf_dir.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return f"wrote {path} (MinimumUid={minimum}, MaximumUid={maximum})"


def normalize(
    system_dir: Path = Path(SYSTEM_DIR),
    conf_dir: Path = Path(CONF_DIR),
    main_conf: Path = Path(MAIN_CONF),
    dry_run: bool = False,
) -> list[str]:
    actions = quarantine_backups(conf_dir, dry_run)
    config = load_effective(system_dir, conf_dir, main_conf)
    if config.valid:
        return actions
    actions.extend(config.problems)
    minimum = max(config.fallback_minimum_uid, 0)
    maximum = max(config.fallback_maximum_uid, minimum + 1)
    repaired: set[str] = set()
    minimum_bad = config.minimum_uid < 0
    maximum_bad = config.maximum_uid <= 0 or config.maximum_uid < config.minimum_uid
    for key, bad, value in (
        ("MinimumUid", minimum_bad, minimum),
        ("MaximumUid", maximum_bad, maximum),
    ):
        if not bad:
            continue
        assignment = config.assignments.get(key)
        editable = assignment is not None and (
            assignment.path == main_conf or assignment.path.parent == conf_dir
        )
        if editable and _rewrite_user_value(assignment.path, key, value, dry_run):
            repaired.add(key)
            actions.append(f"repaired {assignment.path}:{assignment.line} {key}={value}")
    remaining = load_effective(system_dir, conf_dir, main_conf)
    if not remaining.valid:
        actions.append(_write_override(conf_dir, minimum, maximum, dry_run))
        if dry_run:
            return actions
        remaining = load_effective(system_dir, conf_dir, main_conf)
    if not remaining.valid:
        raise RuntimeError(
            "could not repair SDDM user range: " + "; ".join(remaining.problems)
        )
    return actions


def _passwd_lines(passwd_file: Path | None) -> list[str]:
    if passwd_file is not None:
        try:
            return passwd_file.read_text(errors="replace").splitlines()
        except OSError:
            return []
    try:
        result = subprocess.run(
            ["getent", "passwd"], capture_output=True, text=True, check=False
        )
        if result.returncode == 0 and result.stdout:
            return result.stdout.splitlines()
    except OSError:
        pass
    try:
        import pwd

        return [
            ":".join(
                [
                    entry.pw_name,
                    "x",
                    str(entry.pw_uid),
                    str(entry.pw_gid),
                    entry.pw_gecos,
                    entry.pw_dir,
                    entry.pw_shell,
                ]
            )
            for entry in pwd.getpwall()
        ]
    except Exception:
        return []


def list_users(
    system_dir: Path = Path(SYSTEM_DIR),
    conf_dir: Path = Path(CONF_DIR),
    main_conf: Path = Path(MAIN_CONF),
    passwd_file: Path | None = None,
    show_all: bool = False,
) -> list[str]:
    config = load_effective(system_dir, conf_dir, main_conf)
    minimum = config.minimum_uid if config.valid else config.fallback_minimum_uid
    maximum = config.maximum_uid if config.valid else config.fallback_maximum_uid
    if minimum < 0:
        minimum = config.fallback_minimum_uid
    if maximum <= minimum:
        maximum = config.fallback_maximum_uid
    names: list[str] = []
    for line in _passwd_lines(passwd_file):
        fields = line.split(":")
        if len(fields) < 7:
            continue
        name, _, uid_text, _, _, _, shell = fields[:7]
        if not name or name == "root":
            continue
        try:
            uid = int(uid_text)
        except ValueError:
            continue
        if not show_all:
            if uid < minimum or uid > maximum:
                continue
            if name in config.hide_users or shell in config.hide_shells:
                continue
        names.append(name)
    return sorted(set(names))


def _path_default(env_name: str, fallback: str) -> Path:
    return Path(os.environ.get(env_name, fallback))


def _add_paths(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--system-dir", type=Path,
                        default=_path_default("END4PC_SDDM_SYSTEM_DIR", SYSTEM_DIR))
    parser.add_argument("--conf-dir", type=Path,
                        default=_path_default("END4PC_SDDM_DIR", CONF_DIR))
    parser.add_argument("--main-conf", type=Path,
                        default=_path_default("END4PC_SDDM_CONF", MAIN_CONF))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    list_parser = sub.add_parser("list", help="print accounts allowed by SDDM")
    _add_paths(list_parser)
    list_parser.add_argument("all", nargs="?", default="false")
    list_parser.add_argument("--all", action="store_true", dest="all_flag")
    passwd_default = os.environ.get("END4PC_PASSWD_FILE")
    list_parser.add_argument("--passwd-file", type=Path,
                             default=Path(passwd_default) if passwd_default else None)

    effective_parser = sub.add_parser("effective", help="print effective [Users] values")
    _add_paths(effective_parser)

    normalize_parser = sub.add_parser("normalize", help="quarantine backups and repair values")
    _add_paths(normalize_parser)
    normalize_parser.add_argument("--dry-run", action="store_true")

    doctor_parser = sub.add_parser("doctor", help="verify AD account login and home creation")
    doctor_parser.add_argument("--user", required=True)
    _add_paths(doctor_parser)
    doctor_parser.add_argument("--sssd-conf", type=Path, default=Path("/etc/sssd/sssd.conf"))
    doctor_parser.add_argument("--pam-conf", type=Path, default=Path("/etc/pam.d/system-login"))

    args = parser.parse_args(argv)
    try:
        if args.command == "list":
            show_all = args.all_flag or str(args.all).lower() in ("1", "true", "yes", "on")
            for name in list_users(
                args.system_dir, args.conf_dir, args.main_conf,
                passwd_file=args.passwd_file, show_all=show_all,
            ):
                print(name)
            return 0
        if args.command == "effective":
            config = load_effective(args.system_dir, args.conf_dir, args.main_conf)
            print(json.dumps({
                "minimum_uid": config.minimum_uid,
                "maximum_uid": config.maximum_uid,
                "hide_users": config.hide_users,
                "hide_shells": config.hide_shells,
                "fallback_minimum_uid": config.fallback_minimum_uid,
                "fallback_maximum_uid": config.fallback_maximum_uid,
                "valid": config.valid,
                "problems": config.problems,
            }, indent=2))
            return 0
        if args.command == "normalize":
            for action in normalize(
                args.system_dir, args.conf_dir, args.main_conf, dry_run=args.dry_run
            ):
                print(action)
            return 0
        if args.command == "doctor":
            failed = False
            for ok, message in doctor(
                args.user,
                system_dir=args.system_dir,
                conf_dir=args.conf_dir,
                main_conf=args.main_conf,
                sssd_conf=args.sssd_conf,
                pam_conf=args.pam_conf,
            ):
                print(("OK  " if ok else "FAIL") + " " + message)
                failed = failed or not ok
            return 1 if failed else 0
    except (OSError, RuntimeError) as error:
        print(f"sddm-users: {error}", file=sys.stderr)
        return 1
    return 2




def _run_checked(runner, command):
    try:
        result = runner(command, capture_output=True, text=True, check=False)
    except (OSError, FileNotFoundError):
        return False, ""
    return getattr(result, "returncode", 1) == 0, getattr(result, "stdout", "") or ""


def doctor(
    user: str,
    system_dir: Path = Path(SYSTEM_DIR),
    conf_dir: Path = Path(CONF_DIR),
    main_conf: Path = Path(MAIN_CONF),
    sssd_conf: Path = Path("/etc/sssd/sssd.conf"),
    pam_conf: Path = Path("/etc/pam.d/system-login"),
    runner=subprocess.run,
) -> list[tuple[bool, str]]:
    results: list[tuple[bool, str]] = []

    sssd_ok, _ = _run_checked(runner, ["systemctl", "is-active", "sssd"])
    try:
        sssd_text = sssd_conf.read_text(errors="replace")
    except OSError:
        sssd_text = ""
    domain_configured = "id_provider = ad" in sssd_text or "auth_provider = ad" in sssd_text
    results.append((sssd_ok or not domain_configured,
                    "SSSD AD provider is configured" if domain_configured else "no AD domain is configured"))
    results.append((domain_configured or not sssd_conf.exists(),
                    "SSSD configuration file is readable" if sssd_conf.exists() else "SSSD configuration file is missing"))

    ok, passwd_output = _run_checked(runner, ["getent", "passwd", user])
    passwd_line = passwd_output.strip().splitlines()[0] if ok and passwd_output.strip() else ""
    fields = passwd_line.split(":") if passwd_line else []
    results.append((bool(fields), f"{user} resolves through NSS"))
    home = Path(fields[5]) if len(fields) >= 6 else Path("/home") / user
    shell = fields[6] if len(fields) >= 7 else ""
    if fields:
        results.append((Path(shell).is_file() if shell else True, f"login shell is {shell or 'unset'}"))

    try:
        pam_text = pam_conf.read_text(errors="replace")
    except OSError:
        pam_text = ""
    has_mkhomedir = "pam_mkhomedir.so" in pam_text
    results.append((has_mkhomedir, "pam_mkhomedir is configured for home creation"))

    if not home.exists():
        helper_ok, _ = _run_checked(runner, ["mkhomedir_helper", user, "0022"])
        results.append((helper_ok, f"home directory can be created at {home}"))
    else:
        results.append((True, f"home directory exists at {home}"))
    return results

if __name__ == "__main__":
    raise SystemExit(main())
