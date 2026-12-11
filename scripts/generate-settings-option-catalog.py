#!/usr/bin/env python3
"""Seed the authoritative settings option catalog (dev-only, never run in the shell).

Reads the settings page QML, ConfigOptionCatalog, SettingsQuickControls and
DashboardSettingsCatalog, then writes services/SettingsOptionCatalogData.qml.
Ambiguous widgets are corrected through settings-option-catalog-overrides.json.
"""

import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES_DIR = ROOT / "modules/ii/settings/pages"
DATA_FILE = ROOT / "services/SettingsOptionCatalogData.qml"
OVERRIDES_FILE = ROOT / "scripts/settings-option-catalog-overrides.json"

LABELLED = {
    "ConfigSwitch": "switch",
    "ConfigSpinBox": "spin",
    "ConfigSlider": "slider",
    "ConfigComboBox": "select",
    "ConfigSelectionArray": "select",
    "ConfigSelectionShapeArray": "select",
    "ConfigTextArea": "text",
    "ColorSelectionArray": "select",
    "ConfigRow": "row",
}
SECTIONS = {"ContentSection", "ContentSubsection"}
TYPE_NAME = r"[A-Za-z_][\w.]*"
LABEL_RE = re.compile(r'\b(title|text):\s*Translation\.tr\(\s*"((?:[^"\\]|\\.)*)"')
PATH_RE = re.compile(r"Config\.options\.([A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*)")
ICON_RE = re.compile(r'^\s*(?:icon|buttonIcon):\s*"([^"]+)"')
BIND_RE = re.compile(r"^\s*(?:checked|value|currentValue):")


def q(value):
    return json.dumps(value, ensure_ascii=False)


def search_terms(entry):
    keywords = entry.get("keywords") or []
    if isinstance(keywords, str):
        keywords = keywords.split()
    words = [entry.get("label", ""), entry.get("section", ""), entry.get("subsection", "")]
    words.extend(keywords)
    return " ".join(word for word in words if word).lower()


def labels(src):
    """Parse brace blocks and return records with direct-line metadata."""
    lines = src.splitlines()
    depths = []
    stack = []
    records = []
    for i, line in enumerate(lines):
        depth = len(stack)
        block_start_type = None
        m = re.match(r"^\s*(" + TYPE_NAME + r")\s*\{", line)
        if m:
            block_start_type = m.group(1)
        records.append({"line": i, "depth": depth, "type": block_start_type, "ancestors": list(stack)})
        opens = len(re.findall(r"\{", line))
        closes = len(re.findall(r"\}", line))
        for _ in range(closes):
            if stack:
                stack.pop()
        for n in range(opens):
            stack.append({"type": block_start_type if n == 0 and block_start_type else None, "start": i})
    # For each block opener, collect its direct lines until the stack returns.
    for rec in records:
        if not rec["type"]:
            continue
        start = rec["line"]
        level = rec["depth"] + 1
        end = len(lines)
        for j in range(start + 1, len(lines)):
            if records[j]["depth"] < level:
                end = j
                break
        direct = lines[start:end]
        rec["direct"] = [line for line in direct if True]
        rec["label"] = None
        for line in direct:
            m = LABEL_RE.search(line)
            if m:
                rec["label"] = m.group(2).replace('\\"', '"').replace("\\'", "'")
                break
        rec["path"] = None
        for line in direct:
            if BIND_RE.match(line):
                m = PATH_RE.search(line)
                if m:
                    rec["path"] = m.group(1)
                    break
        if rec["path"] is None:
            for line in direct:
                m = PATH_RE.search(line)
                if m:
                    rec["path"] = m.group(1)
                    break
        rec["icon"] = ""
        for line in direct:
            m = ICON_RE.match(line)
            if m:
                rec["icon"] = m.group(1)
                break
    return records


def page_map():
    src = (ROOT / "services/SettingsPages.qml").read_text()
    result = {}
    for m in re.finditer(r'\{\s*id:\s*"([^"]+)".*?file:\s*"([^"]+)"', src):
        result[m.group(2)] = m.group(1)
    return result


def quick_keys():
    src = (ROOT / "services/SettingsQuickControls.qml").read_text()
    return set(re.findall(r'^\s*"([^"]+)"\s*:', src, re.M))


def control_key(page_id, section, subsection, label, keys):
    candidates = []
    if section and subsection:
        candidates.append(f"{page_id}:{section}/{subsection}/{label}")
    if section:
        candidates.append(f"{page_id}:{section}/{label}")
    candidates.append(f"{page_id}:{label}")
    return next((c for c in candidates if c in keys), "")


def classic_entries(overrides):
    entries = []
    path_overrides = overrides.get("pathOverrides", {})
    pid_by_file = page_map()
    keys = quick_keys()
    for path in sorted(PAGES_DIR.glob("*.qml")):
        if path.name == "AllSettingsConfig.qml":
            continue  # ConfigOptionCatalog is the source of truth for this pane
        page_id = pid_by_file.get(path.name, path.stem)
        records = labels(path.read_text())
        by_start = {rec["line"]: rec for rec in records if rec["type"]}

        def ancestor_names(rec):
            section = subsection = ""
            for ancestor in rec["ancestors"]:
                if not ancestor:
                    continue
                parent = by_start.get(ancestor["start"], ancestor)
                if parent.get("type") == "ContentSection" and parent.get("label") and not section:
                    section = parent["label"]
                if parent.get("type") == "ContentSubsection" and parent.get("label"):
                    subsection = parent["label"]
            return section, subsection

        # A section entry whose identity matches an existing option (e.g. the
        # Bluetooth switch inside the Bluetooth block) would dedup that option
        # away; the option already makes the block findable, so skip the
        # section entry in that case.
        option_keys = set()
        for rec in records:
            if rec["type"] in LABELLED and rec.get("label"):
                opt_section, opt_subsection = ancestor_names(rec)
                opt_path = rec["path"] or path_overrides.get(rec["label"], "")
                option_keys.add((page_id, opt_section, opt_subsection, rec["label"], opt_path))

        for rec in records:
            if not rec["type"] or not rec["label"]:
                continue
            section, subsection = ancestor_names(rec)
            if rec["type"] in SECTIONS:
                # A collapsible block is searchable by its own title even when
                # every row inside it is a custom widget (e.g. IdleTimerRow)
                # that the LABELLED walker below does not index as an option.
                if rec["type"] == "ContentSubsection" and section:
                    entry_section, entry_subsection = section, rec["label"]
                else:
                    entry_section, entry_subsection = rec["label"], ""
                if (page_id, entry_section, entry_subsection, rec["label"], "") in option_keys:
                    continue
                entry = {
                    "kind": "section",
                    "path": "",
                    "label": rec["label"],
                    "pageId": page_id,
                    "section": entry_section,
                    "subsection": entry_subsection,
                    "icon": rec["icon"],
                    "type": "",
                    "controlKey": "",
                    "keywords": [],
                }
                override = overrides.get(f"{page_id}|{entry_section}|{entry_subsection}|{rec['label']}")
                if override:
                    entry.update(override)
                entries.append(entry)
                continue
            if rec["type"] not in LABELLED:
                continue
            entry = {
                "path": rec["path"] or path_overrides.get(rec["label"], ""),
                "label": rec["label"],
                "pageId": page_id,
                "section": section,
                "subsection": subsection,
                "icon": rec["icon"],
                "type": LABELLED[rec["type"]],
                "controlKey": control_key(page_id, section, subsection, rec["label"], keys),
                "keywords": [],
            }
            override = overrides.get(f"{page_id}|{section}|{subsection}|{rec['label']}")
            if override:
                entry.update(override)
            entries.append(entry)
    return entries


def override_entries(overrides):
    entries = []
    override = overrides.get("configOptionCatalog") or {}
    for section in re.findall(r'title:\s*"([^"]+)"', (ROOT / "services/ConfigOptionCatalog.qml").read_text()):
        pass
    src = (ROOT / "services/ConfigOptionCatalog.qml").read_text()
    current_section = ""
    for line in src.splitlines():
        m = re.match(r'\s*title:\s*"([^"]+)"', line)
        if m:
            current_section = m.group(1)
            continue
        m = re.match(r'\s*\{\s*path:\s*"([^"]+)",\s*label:\s*"([^"]+)",\s*type:\s*"([^"]+)"(?:,\s*icon:\s*"([^"]+)")?', line)
        if not m:
            continue
        entry = {
            "path": m.group(1),
            "label": m.group(2),
            "pageId": "all-settings",
            "section": current_section,
            "subsection": "",
            "icon": m.group(4) or "tune",
            "type": m.group(3),
            "controlKey": "",
            "keywords": [],
        }
        tail = line[m.end():]
        frm = re.search(r"from:\s*(-?\d+(?:\.\d+)?)", tail)
        to = re.search(r"\bto:\s*(-?\d+(?:\.\d+)?)", tail)
        options = re.search(r"options:\s*\[([^\]]*)\]", tail)
        if frm:
            entry["from"] = float(frm.group(1))
        if to:
            entry["to"] = float(to.group(1))
        if options:
            entry["options"] = re.findall(r'"([^"]*)"', options.group(1))
        key = f"all-settings|{current_section}||{m.group(2)}"
        if key in override:
            entry.update(override[key])
        entries.append(entry)
    return entries


def hyprland_page_id(key):
    low = key.lower()
    if "input:" in low or "kb_" in low or "touchpad" in low or "mouse" in low:
        return "hyprland-input"
    if "dwindle:" in low or "master:" in low or "split" in low:
        return "hyprland-layout"
    if "decoration:" in low or "border" in low or "shadow" in low or "corner" in low:
        return "hyprland-decoration"
    if "monitor" in low or "display" in low or "resolution" in low:
        return "hyprland-displays"
    if "startup" in low or "exec" in low:
        return "hyprland-startup"
    return "hyprland-behaviour"


def dashboard_page_ids():
    return {
        "Appearance": "appearance",
        "Bar": "bar",
        "Desktop": "desktop",
        "Dock": "dock",
        "Lock": "lock",
        "General": "general",
        "Hyprland": "hyprland-layout",
        "Interface": "interface",
        "Keyboard": "keyboard",
        "Services": "services",
        "Tools": "tools",
    }


def dashboard_entries(overrides):
    src = (ROOT / "modules/ii/settings/DashboardSettingsCatalog.qml").read_text()
    page_ids = dashboard_page_ids()
    entries = []
    current_page = current_title = ""
    for line in src.splitlines():
        m = re.match(r'\s*page:\s*Translation\.tr\("([^"]+)"\)', line)
        if m:
            current_page = m.group(1)
            continue
        m = re.search(r'title:\s*Translation\.tr\("([^"]+)"\)', line)
        if m and "cards:" not in line:
            current_title = m.group(1)
            continue
        if "cards:" in line:
            m = re.search(r'title:\s*Translation\.tr\("([^"]+)"\)', line)
            if m:
                current_title = m.group(1)
            continue
        m = re.match(r'\s*\{(?P<body>[^}]*key:\s*"([^"]+)".*?title:\s*Translation\.tr\("([^"]+)"\).*?)\}', line)
        if not m:
            continue
        body, key, title = m.group(1), m.group(2), m.group(3)
        icon = re.search(r'icon:\s*"([^"]+)"', body)
        kind = re.search(r'type:\s*"([^"]+)"', body)
        kw = re.search(r'kw:\s*"([^"]+)"', body)
        page_id = hyprland_page_id(key) if current_page == "Hyprland" else page_ids.get(current_page, "all")
        entry = {
            "path": key,
            "label": title,
            "pageId": page_id,
            "section": current_title,
            "subsection": "",
            "icon": icon.group(1) if icon else "tune",
            "type": {"toggle": "switch", "combo": "select"}.get(kind.group(1) if kind else "", kind.group(1) if kind else "switch"),
            "controlKey": key,
            "keywords": kw.group(1).split() if kw else [],
        }
        override = overrides.get(f"dashboard|{key}")
        if override:
            entry.update(override)
        entries.append(entry)
    return entries


def qml_entry(entry):
    fields = ["kind", "path", "label", "pageId", "section", "subsection", "icon", "type", "controlKey"]
    parts = [f'{f}: {q(entry.get(f, "option" if f == "kind" else ""))}' for f in fields]
    parts.append(f"searchTerms: {q(search_terms(entry))}")
    for name in ("from", "to"):
        if name in entry:
            parts.append(f"{name}: {entry[name]}")
    if entry.get("options"):
        parts.append("options: [" + ", ".join(q(k) for k in entry["options"]) + "]")
    if entry.get("keywords"):
        parts.append("keywords: [" + ", ".join(q(k) for k in entry["keywords"]) + "]")
    return "        { " + ", ".join(parts) + " }"


def render(entries, page_ids):
    lines = [
        "// Generated by scripts/generate-settings-option-catalog.py. Do not edit.",
        "// Regenerate: python3 scripts/generate-settings-option-catalog.py",
        "pragma Singleton",
        "import QtQuick",
        "import Quickshell",
        "",
        "Singleton {",
        "    readonly property var entries: [",
    ]
    lines.extend(qml_entry(e) + "," for e in entries)
    lines += [
        "    ]",
        "",
        "    readonly property var dashboardPageIds: ({",
    ]
    lines.extend(f"        {q(k)}: {q(v)}," for k, v in sorted(page_ids.items()))
    lines += [
        "    })",
        "}",
        "",
    ]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if the committed file is stale")
    args = parser.parse_args()
    overrides = json.loads(OVERRIDES_FILE.read_text()) if OVERRIDES_FILE.exists() else {}
    entries = classic_entries(overrides) + override_entries(overrides.get("advanced", {})) + dashboard_entries(overrides)
    seen = set()
    unique = []
    for entry in entries:
        key = (entry["pageId"], entry["section"], entry["subsection"], entry["label"], entry["path"])
        if key in seen:
            continue
        seen.add(key)
        unique.append(entry)
    output = render(unique, dashboard_page_ids())
    if args.check:
        if not DATA_FILE.exists() or DATA_FILE.read_text() != output:
            raise SystemExit("settings option catalog is stale; run python3 scripts/generate-settings-option-catalog.py")
        return
    DATA_FILE.write_text(output)
    print(f"wrote {len(unique)} entries to {DATA_FILE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
