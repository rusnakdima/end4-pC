"""Integrity checks for the generated settings option catalog."""

import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "services/SettingsOptionCatalogData.qml"
GENERATOR = ROOT / "scripts/generate-settings-option-catalog.py"


def entries():
    text = DATA.read_text()
    result = []
    for line in text.splitlines():
        if "{ " not in line or "pageId:" not in line:
            continue
        def field(name):
            m = re.search(rf'\b{name}:\s*"([^"]*)"', line)
            return m.group(1) if m else ""
        result.append({
            "kind": field("kind"),
            "path": field("path"), "label": field("label"), "pageId": field("pageId"),
            "section": field("section"), "subsection": field("subsection"),
            "type": field("type"), "controlKey": field("controlKey"),
            "searchTerms": field("searchTerms"),
        })
    return result


def test_generated_catalog_is_current():
    result = subprocess.run(["python3", str(GENERATOR), "--check"], cwd=ROOT,
                            text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr


def test_catalog_entries_have_unique_identity():
    rows = entries()
    assert len(rows) > 400
    identities = [(r["pageId"], r["section"], r["subsection"], r["label"], r["path"]) for r in rows]
    assert len(identities) == len(set(identities))


def test_every_entry_has_a_page_and_label():
    # Service-backed controls (SystemAppearance, hardware state, actions) have
    # no Config.options path; they are still searchable by label and deep link.
    for row in entries():
        assert row["label"], row
        assert row["pageId"], row


def test_every_entry_has_a_lowercase_vocabulary():
    for row in entries():
        assert row["searchTerms"], row
        assert row["searchTerms"] == row["searchTerms"].lower(), row


def test_catalog_has_section_entries_for_every_block_title():
    # Section (collapsible block) titles are searchable in their own right:
    # searching "Idle" must find the Idle block on the Behaviour page even
    # though its rows are custom widgets the option walker does not label.
    rows = [r for r in entries() if r["kind"] == "section"]
    assert len(rows) >= 100, len(rows)
    idle = [r for r in rows if r["pageId"] == "hyprland-behaviour"
            and r["section"] == "Idle" and r["label"] == "Idle"]
    assert idle, "no section entry for the Idle block"
    for row in rows:
        assert row["path"] == "", row
        assert row["label"].lower() in row["searchTerms"], row


def test_advanced_options_are_owned_by_all_settings():
    catalog = (ROOT / "services/ConfigOptionCatalog.qml").read_text()
    paths = re.findall(r'path:\s*"([^"]+)"', catalog)
    assert paths
    rows = [r for r in entries() if r["path"] in paths]
    assert len(rows) == len(paths)
    assert {r["pageId"] for r in rows} == {"all-settings"}


def test_dashboard_page_map_covers_all_dashboard_pages():
    text = (ROOT / "modules/ii/settings/DashboardSettingsCatalog.qml").read_text()
    names = set(re.findall(r'page:\s*Translation\.tr\("([^"]+)"\)', text))
    mapped = set(re.findall(r'"([^"]+)":\s*"[^"]+"', DATA.read_text().split("dashboardPageIds")[1]))
    assert names <= mapped, names - mapped
