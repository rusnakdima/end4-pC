from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "modules/ii/settings/pages/ControlCenterConfig.qml"
text = SRC.read_text()

assert "Sidebar quick toggles are configured in Quick settings" not in text, \
    "misleading Control Center note card still present"
assert 'title: Translation.tr("Control Center toggles")' in text, \
    "Control Center toggles section title missing"
assert "Related settings" in text and 'openSettingsAt("quick"' in text, \
    "clearly labeled Quick settings deep link missing"
print("CONTROL_CENTER_CONTENT_OK")
