#!/usr/bin/env python3
"""Pure helpers for remembering and restoring a Hyprland window layout.

hypr-persist owns the session TOML. This module only reads it to generate
workspace→monitor bindings and to find windows that did not come back after a
restore. No Hyprland connection is opened here; callers supply the JSON they
get from `hyprctl`.
"""

import argparse
import collections
import json
import shlex
import tomllib
from pathlib import Path

START = "-- >>> end4-pC session workspaces"
END = "-- <<< end4-pC session workspaces"


def read_windows(path: Path) -> list[dict[str, str]]:
    """Return the `[[window]]` entries of a hypr-persist session file."""
    with open(path, "rb") as fh:
        data = tomllib.load(fh)
    windows = []
    for raw in data.get("window", []):
        windows.append({
            "app_id": str(raw.get("app_id", "")),
            "launch_cmd": str(raw.get("launch_cmd", "")),
            "workspace": str(raw.get("workspace", "")),
            "monitor": str(raw.get("monitor", "")),
        })
    return windows


def _workspace_key(value: str):
    try:
        return (0, int(value), "")
    except ValueError:
        return (1, 0, value)


def build_rules(windows: list[dict[str, str]], connected: list[str]) -> str:
    """Render the managed Lua block binding saved workspaces to monitors."""
    pairs = set()
    for window in windows:
        monitor = window.get("monitor", "")
        workspace = window.get("workspace", "")
        if not monitor or not workspace or monitor not in connected:
            continue
        pairs.add((workspace, monitor))
    def q(value: str) -> str:
        return json.dumps(value, ensure_ascii=False)

    lines = [START]
    for workspace, monitor in sorted(pairs, key=lambda pair: (_workspace_key(pair[0]), pair[1])):
        lines.append('hl.workspace_rule({ workspace = %s, monitor = %s })'
                     % (q(workspace), q(monitor)))
    lines.append(END)
    return "\n".join(lines) + "\n"


def render_file(existing: str, block: str) -> str:
    """Replace the managed block, preserving everything outside its markers."""
    if START in existing and END in existing:
        before = existing[:existing.index(START)]
        after = existing[existing.index(END) + len(END):]
        existing = before + after.lstrip("\n")
    else:
        existing = existing.rstrip("\n")
    if existing:
        return existing.rstrip("\n") + "\n" + block
    return block


TERMINAL_CLASS = "kitty"
TERMINAL_LAUNCH_CMD = "kitty"


def _monitor_names(monitors_json: str) -> dict:
    try:
        monitors = json.loads(monitors_json or "[]")
        return {m["id"]: str(m.get("name", "")) for m in monitors
                if isinstance(m, dict) and "id" in m}
    except (TypeError, ValueError):
        return {}


def terminal_windows(clients_json: str, monitors_json: str = "") -> list[dict]:
    """Open kitty windows from `hyprctl -j clients`, safe to reopen.

    kitty is excluded from hypr-persist (the daemon reapplies a saved
    fullscreen flag, reopening a maximized terminal over every app), so
    the custom layer records it instead — always with fullscreen off.
    Windows on special workspaces (minimized stash) are not restored.
    """
    try:
        clients = json.loads(clients_json or "[]")
    except (TypeError, ValueError):
        return []
    names = _monitor_names(monitors_json)
    windows = []
    for client in clients:
        if not isinstance(client, dict) or client.get("class") != TERMINAL_CLASS:
            continue
        workspace = client.get("workspace") or {}
        name = str(workspace.get("name", "")) if isinstance(workspace, dict) else str(workspace)
        if not name or name.startswith("special:"):
            continue
        windows.append({
            "app_id": TERMINAL_CLASS,
            "launch_cmd": TERMINAL_LAUNCH_CMD,
            "workspace": name,
            "monitor": names.get(client.get("monitor"), ""),
            "floating": bool(client.get("floating")),
            "fullscreen": False,
            "position": [int(v) for v in client.get("at", [])[:2]] if client.get("at") else [],
            "size": [int(v) for v in client.get("size", [])[:2]] if client.get("size") else [],
        })
    return windows


def _toml_value(value) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, list):
        return "[" + ", ".join(str(int(v)) for v in value) + "]"
    return json.dumps(str(value), ensure_ascii=False)


def render_terminal_block(windows: list[dict]) -> str:
    lines = []
    for window in windows:
        lines.append("[[window]]")
        for key in ("app_id", "launch_cmd", "workspace", "monitor",
                    "floating", "fullscreen", "position", "size"):
            if key in window:
                lines.append("%s = %s" % (key, _toml_value(window[key])))
        lines.append("")
    return "\n".join(lines)


def inject_terminal_windows(path: Path, clients_json: str,
                            monitors_json: str = "") -> int:
    """Append open kitty windows the file does not already record.

    Matching is a multiset over (app_id, workspace, monitor), so running
    this twice with the same clients appends nothing the second time.
    Returns the number of windows appended.
    """
    existing = read_windows(path) if path.exists() else []
    counts = collections.Counter(
        (w.get("app_id", ""), w.get("workspace", ""), w.get("monitor", ""))
        for w in existing if w.get("app_id") == TERMINAL_CLASS
    )
    appended = []
    for window in terminal_windows(clients_json, monitors_json):
        key = (window["app_id"], window["workspace"], window["monitor"])
        if counts[key] > 0:
            counts[key] -= 1
            continue
        appended.append(window)
    if not appended:
        return 0
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    if text and not text.endswith("\n"):
        text += "\n"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text + render_terminal_block(appended), encoding="utf-8")
    return len(appended)


def write_terminal_snapshot(path: Path, clients_json: str,
                            monitors_json: str = "") -> int:
    """Rewrite the periodic kitty sidecar from the current clients.

    Unlike inject (one-shot at save time, into a file the daemon will
    overwrite), the sidecar is ours alone: a closed terminal disappears
    from it at the next snapshot instead of being resurrected at login.
    """
    windows = terminal_windows(clients_json, monitors_json)
    text = '[session]\nname = "terminal"\n\n' + render_terminal_block(windows)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    return len(windows)


def merge_windows(base: list[dict[str, str]],
                  extra: list[dict[str, str]]) -> list[dict[str, str]]:
    """Union two window lists by multiset over (app_id, workspace).

    `last.toml` and the terminal sidecar can describe the same kitty window
    (prepare-exit injects it into the session; the periodic snapshot has it
    too). Concatenating them would count it twice and reconcile would then
    relaunch an extra terminal, so duplicates collapse to the larger count.
    """
    counts = collections.Counter(
        (w.get("app_id", ""), w.get("workspace", "")) for w in base)
    merged = list(base)
    for window in extra:
        key = (window.get("app_id", ""), window.get("workspace", ""))
        if counts[key] > 0:
            counts[key] -= 1
            continue
        merged.append(window)
    return merged


# Commands that only wrap the real app. Matching a shell's basename would
# mark every wrapped entry as running, so they are never used as a match.
WRAPPER_BINARIES = {"sh", "bash", "dash", "zsh", "ksh", "fish", "env", "sudo", "doas"}

# A name that short is too likely to be a prefix of something unrelated.
MIN_PREFIX_MATCH = 5


def _basename(token: str) -> str:
    token = token.strip()
    return token.rsplit("/", 1)[-1] if token else ""


def running_executables(proc_root: Path) -> set[str]:
    """Basenames of the executables of every live process under `proc_root`.

    argv[0] and absolute-path arguments are collected so launcher-style
    entries (a JVM whose argv[0] is `java` but whose argument is the app
    launcher) still match. Unreadable processes are skipped.
    """
    names: set[str] = set()
    try:
        entries = list(proc_root.iterdir())
    except OSError:
        return names
    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            raw = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        argv = [part.decode("utf-8", "replace") for part in raw.split(b"\0") if part]
        for index, arg in enumerate(argv):
            if index == 0 or arg.startswith("/"):
                name = _basename(arg)
                if name:
                    names.add(name)
    return names


def _matches_running(name: str, running: set[str]) -> bool:
    if len(name) < 4:
        return False
    for other in running:
        if len(other) < 4:
            continue
        if name == other:
            return True
        if min(len(name), len(other)) >= MIN_PREFIX_MATCH \
                and (name.startswith(other) or other.startswith(name)):
            return True
    return False


def command_running(launch_cmd: str, running: set[str]) -> bool:
    """True when a process for this launch command is already alive.

    Used to leave a window alone while the app is still starting: the
    hypr-persist daemon restores windows one by one, waiting up to 15 s for
    each, so a reconcile pass seconds after login sees many windows that are
    launched but not mapped yet. Relaunching those is what opened apps twice.
    """
    try:
        argv = shlex.split(launch_cmd)
    except ValueError:
        argv = launch_cmd.split()
    if not argv:
        return False
    first = _basename(argv[0])
    if not first or first in WRAPPER_BINARIES:
        return False
    if _matches_running(first, running):
        return True
    return any(_matches_running(_basename(token), running)
               for token in argv[1:] if token.startswith("/"))


def missing_windows(windows: list[dict[str, str]], clients_json: str,
                    live: list[str], running: set[str] | None = None) -> list[dict[str, str]]:
    """Return saved windows not present in the live client list.

    Both `hyprctl -j clients` objects and explicit `CLASS:WS` entries count as
    live windows. Matching is by multiset so two windows of the same class on
    different workspaces stay distinct. When `running` is given, a window whose
    app process is alive but has no client yet counts as pending, not missing.
    """
    present = collections.Counter()
    for entry in live:
        if ":" in entry:
            present[tuple(entry.rsplit(":", 1))] += 1
    try:
        clients = json.loads(clients_json or "[]")
    except (TypeError, ValueError):
        clients = []
    for client in clients:
        if not isinstance(client, dict):
            continue
        klass = str(client.get("class", ""))
        workspace = client.get("workspace") or {}
        name = str(workspace.get("name", "")) if isinstance(workspace, dict) else str(workspace)
        if klass and name:
            present[(klass, name)] += 1

    missing = []
    for window in windows:
        cmd = window.get("launch_cmd", "").strip()
        if not cmd:
            continue
        key = (window.get("app_id", ""), window.get("workspace", ""))
        if present[key]:
            present[key] -= 1
            continue
        if running is not None and command_running(cmd, running):
            continue
        missing.append(window)
    return missing


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    rules = sub.add_parser("rules", help="print the managed Lua block")
    rules.add_argument("--session", required=True, type=Path)
    rules.add_argument("--monitors-json", required=True)

    write = sub.add_parser("write", help="write the managed block into a Lua file")
    write.add_argument("--session", required=True, type=Path)
    write.add_argument("--monitors-json", required=True)
    write.add_argument("--file", required=True, type=Path)

    missing = sub.add_parser("missing", help="list saved windows that are not live")
    missing.add_argument("--session", required=True, type=Path)
    missing.add_argument("--extra-session", type=Path, default=None,
                         help="also consider this file's windows (terminal sidecar)")
    missing.add_argument("--clients-json", default="[]")
    missing.add_argument("--live", action="append", default=[])
    missing.add_argument("--proc-root", type=Path, default=None,
                         help="treat apps with a live process here as pending (e.g. /proc)")

    inject = sub.add_parser("inject-terminal", help="record open kitty windows in a session file")
    inject.add_argument("--session", required=True, type=Path)
    inject.add_argument("--clients-json", default="[]")
    inject.add_argument("--monitors-json", default="")

    snapshot = sub.add_parser("snapshot-terminal", help="rewrite the kitty sidecar snapshot")
    snapshot.add_argument("--file", required=True, type=Path)
    snapshot.add_argument("--clients-json", default="[]")
    snapshot.add_argument("--monitors-json", default="")

    args = parser.parse_args()

    if args.command == "inject-terminal":
        print(inject_terminal_windows(args.session, args.clients_json, args.monitors_json))
        return
    if args.command == "snapshot-terminal":
        print(write_terminal_snapshot(args.file, args.clients_json, args.monitors_json))
        return

    windows = read_windows(args.session)
    if args.command == "missing" and args.extra_session is not None \
            and args.extra_session.exists():
        windows = merge_windows(windows, read_windows(args.extra_session))

    if args.command == "rules":
        try:
            monitors = [m.get("name", "") for m in json.loads(args.monitors_json)]
        except (TypeError, ValueError):
            monitors = []
        print(build_rules(windows, monitors), end="")
    elif args.command == "write":
        try:
            monitors = [m.get("name", "") for m in json.loads(args.monitors_json)]
        except (TypeError, ValueError):
            monitors = []
        try:
            existing = args.file.read_text(encoding="utf-8")
        except OSError:
            existing = ""
        args.file.parent.mkdir(parents=True, exist_ok=True)
        args.file.write_text(render_file(existing, build_rules(windows, monitors)),
                             encoding="utf-8")
    elif args.command == "missing":
        running = running_executables(args.proc_root) if args.proc_root else None
        print(json.dumps(missing_windows(windows, args.clients_json, args.live, running)))


if __name__ == "__main__":
    main()
