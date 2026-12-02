"""Guard the shared percent step used by brightness, keyboard backlight and volume."""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(relative_path):
    return (ROOT / relative_path).read_text()


def test_config_declares_the_shared_step():
    config = read("modules/common/Config.qml")
    assert "property real valueScrollStep: 5" in config


def test_brightness_uses_the_shared_step():
    brightness = read("services/Brightness.qml")
    assert "Config.options.interactions.valueScrollStep" in brightness
    for literal in (
        "monitor.brightness + 0.05",
        "monitor.brightness - 0.05",
        "Hyprsunset.gamma + 5",
        "Hyprsunset.gamma - 5",
        "brightnessPercent + 5",
        "brightnessPercent - 5",
    ):
        assert literal not in brightness, f"hardcoded step remains: {literal}"


def test_audio_uses_the_shared_step():
    audio = read("services/Audio.qml")
    assert "Config.options.interactions.valueScrollStep" in audio
    assert "currentVolume < 0.1 ? 0.01 : 0.02" not in audio


if __name__ == "__main__":
    for name, test in sorted(globals().items()):
        if name.startswith("test_") and callable(test):
            test()
            print(f"PASS {name}")
