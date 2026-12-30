import subprocess
import sys
from pathlib import Path

PATCH = Path(__file__).resolve().parents[1] / "scripts/hyprland/patch-pip-size.py"
MATCH = r'{ title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }'


def test_only_stock_pip_size_is_removed(tmp_path):
    path = tmp_path / "rules.lua"
    forced = 'hl.window_rule({ match = ' + MATCH + ', size = { "(monitor_w*0.25)", "(monitor_h*0.25)" } })\n'
    keep = (
        'hl.window_rule({ match = ' + MATCH + ', keep_aspect_ratio = true })\n'
        + forced.replace(MATCH, '{ class = "other" }')
        + forced.replace("0.25", "0.35")
        + 'hl.window_rule({ match = PIP_MATCH, pin = true })\n'
    )
    path.write_text(forced + keep)
    path.chmod(0o640)
    subprocess.run([sys.executable, PATCH, path], check=True)
    assert path.read_text() == keep
    assert path.stat().st_mode & 0o777 == 0o640
    inode = path.stat().st_ino
    subprocess.run([sys.executable, PATCH, path], check=True)
    assert path.stat().st_ino == inode
