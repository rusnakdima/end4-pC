#!/usr/bin/env bash
#
# End-to-end diagnostic for the voice assistant / dictation chain:
#   commands + venv + model -> offline transcribe (EN/RU fixtures)
#   -> offline stream segments -> live microphone capture levels.
#
# Nothing here types into your apps or talks to the AI: fixtures are
# synthesized with espeak-ng and the live check only records 3 seconds
# to a temp file and reports its levels. Exit code is non-zero when a
# hard check fails; level warnings (clipping / near-silence) are printed
# as WARN lines for the user to act on in the sound settings.
#
# Usage:
#   check-stt.sh [--offline] [--model MODEL]
# Defaults: model from ~/.config/illogical-impulse/config.json (stt.model),
# falling back to "base".
set -u

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
venv_sh="$script_dir/stt-venv.sh"

offline=0
model=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --offline) offline=1 ;;
        --model) shift; model="${1:-}" ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

config_path="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
if [[ -z "$model" && -f "$config_path" ]]; then
    model="$(python3 -c 'import json,sys
try:
    print(json.load(open(sys.argv[1])).get("stt", {}).get("model") or "base")
except Exception:
    print("base")' "$config_path" 2>/dev/null || echo base)"
fi
model="${model:-base}"

configured_source=""
if [[ -f "$config_path" ]]; then
    configured_source="$(python3 -c 'import json,sys
try:
    print(json.load(open(sys.argv[1])).get("stt", {}).get("source") or "")
except Exception:
    print("")' "$config_path" 2>/dev/null || echo "")"
fi

failures=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

echo "== check-stt: model=$model source=${configured_source:-<pipewire default>} =="

for cmd in pw-record paplay ffmpeg; do
    if command -v "$cmd" > /dev/null 2>&1; then
        pass "command $cmd found"
    else
        fail "command $cmd missing (install pipewire-audio / ffmpeg)"
    fi
done

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

run_backend() {
    # run_backend <args...> — the venv backend, stdout+stderr merged caller-side
    timeout 300 bash "$venv_sh" "$@"
}

have_espeak=0
if command -v espeak-ng > /dev/null 2>&1; then
    have_espeak=1
    pass "espeak-ng found (synthetic fixtures)"
else
    echo "WARN: espeak-ng missing — offline fixture checks will be skipped"
fi

if [[ "$have_espeak" -eq 1 ]]; then
    espeak-ng -s 140 -w "$workdir/en.wav" "Hello voice assistant, this is a dictation test." 2>/dev/null
    if run_backend transcribe --audio "$workdir/en.wav" --model "$model" --language auto --device cpu --compute-type int8 > "$workdir/en.json" 2> "$workdir/en.log"; then
        if grep -qi '"text": "[^"]*hello' "$workdir/en.json"; then
            pass "offline transcribe EN: $(cat "$workdir/en.json")"
        else
            fail "offline transcribe EN returned unexpected text: $(cat "$workdir/en.json")"
        fi
    else
        fail "offline transcribe EN backend failed: $(cat "$workdir/en.json" "$workdir/en.log" 2>/dev/null | head -3)"
    fi

    if run_backend stream --audio "$workdir/en.wav" --model "$model" --language auto --device cpu --compute-type int8 > "$workdir/en-stream.jsonl" 2> "$workdir/en-stream.log"; then
        if grep -q '"type": "segment"' "$workdir/en-stream.jsonl"; then
            pass "offline stream emitted a segment ($(grep -c '"type": "segment"' "$workdir/en-stream.jsonl") segment line)"
        else
            fail "offline stream emitted no segment: $(cat "$workdir/en-stream.jsonl")"
        fi
        grep "stream stats" "$workdir/en-stream.log" | sed 's/^/INFO: /' || true
    else
        fail "offline stream backend failed: $(cat "$workdir/en-stream.log" | head -3)"
    fi

    espeak-ng -v ru -s 140 -w "$workdir/ru.wav" "Привет, это голосовой помощник, тест распознавания." 2>/dev/null
    if [[ -s "$workdir/ru.wav" ]] && run_backend transcribe --audio "$workdir/ru.wav" --model "$model" --language auto --device cpu --compute-type int8 > "$workdir/ru.json" 2>/dev/null; then
        if grep -q '"language": "ru"' "$workdir/ru.json"; then
            pass "offline transcribe RU detected as ru: $(cat "$workdir/ru.json")"
        else
            fail "offline transcribe RU not detected as ru: $(cat "$workdir/ru.json")"
        fi
    else
        echo "WARN: Russian fixture check skipped or failed (espeak ru voice unavailable)"
    fi
fi

if [[ "$offline" -eq 0 ]] && command -v pw-record > /dev/null 2>&1; then
    capture_cmd=(pw-record --rate 16000 --channels 1 --format s16)
    if [[ -n "$configured_source" ]]; then
        capture_cmd+=(--target "$configured_source")
    fi
    capture_cmd+=("$workdir/live.wav")
    echo "INFO: recording 3 s from ${configured_source:-pipewire default} — speak now if you want a level reading"
    "${capture_cmd[@]}" > /dev/null 2>&1 &
    capture_pid=$!
    # Safety net in case SIGINT does not stop the recorder.
    (sleep 8; kill -9 "$capture_pid" 2>/dev/null) &
    watchdog_pid=$!
    sleep 3
    kill -INT "$capture_pid" 2>/dev/null
    wait "$capture_pid" 2>/dev/null
    kill "$watchdog_pid" 2>/dev/null
    if [[ -s "$workdir/live.wav" ]]; then
        pass "live capture produced audio ($(stat -c%s "$workdir/live.wav") bytes)"
        python3 - "$workdir/live.wav" <<'PY'
import array, sys, wave
try:
    with wave.open(sys.argv[1]) as handle:
        rate = handle.getframerate()
        samples = array.array("h")
        samples.frombytes(handle.readframes(handle.getnframes()))
except Exception as exc:
    print(f"WARN: could not read live capture: {exc}")
    raise SystemExit
# Skip the first 0.5 s: pw-record emits a loud startup transient there.
body = samples[int(rate * 0.5):]
if not body:
    print("WARN: live capture is shorter than 0.5 s")
    raise SystemExit
peak = max(abs(value) for value in body) / 32768.0
rms = (sum(value * value for value in body) / len(body)) ** 0.5 / 32768.0
print(f"INFO: live levels after startup: peak={peak:.3f} rms={rms:.4f} seconds={len(samples) / rate:.1f}")
if peak >= 0.999:
    print("WARN: capture clips at full scale — lower the mic gain/boost in sound settings")
if rms < 0.0005:
    print("WARN: capture is near-silent — check the mic source, mute state and gain")
PY
    else
        fail "live capture produced no audio (source '${configured_source:-default}' unavailable?)"
    fi
fi

if [[ "$failures" -gt 0 ]]; then
    echo "== check-stt: $failures failure(s) =="
    exit 1
fi
echo "== check-stt: all hard checks passed =="
