"""Parakeet (transcribe-cpp / GGUF) speech-to-text backend for end4-pC.

Uses the exact same model, Silero VAD, and native `libtranscribe.so` runtime
that T3 Code ships and downloads locally:

  model: ~/.t3/userdata/speech/models/parakeet-unified-en-0.6b-Q8_0.gguf
  vad:   ~/.t3/userdata/speech/models/silero-vad-v6.2-F32.gguf
  lib:   /opt/t3code-nightly-bin/resources/app.asar.unpacked/node_modules/
         @transcribe-cpp/linux-x64-cpu-vulkan/libtranscribe.so

All paths can be overridden via CLI flags or environment variables
(`TRANSCRIBE_CPP_DIR`, `PARAKEET_MODEL_PATH`, `SILERO_VAD_MODEL_PATH`).
"""

import ctypes
import json
import os
import sys
import threading
import time

SAMPLE_RATE = 16000
FRAME_MS = 20
FRAME_SAMPLES = SAMPLE_RATE * FRAME_MS // 1000
FRAME_BYTES = FRAME_SAMPLES * 2  # signed 16-bit little endian

DEFAULT_RUNTIME_DIRS = (
    "/opt/t3code-nightly-bin/resources/app.asar.unpacked/node_modules/@transcribe-cpp/linux-x64-cpu-vulkan",
)
DEFAULT_MODEL_PATHS = (
    os.path.expanduser(
        "~/.t3/userdata/speech/models/whisper-large-v3-turbo-Q8_0.gguf"
    ),
    os.path.expanduser(
        "~/.t3/userdata/speech/models/parakeet-tdt-0.6b-v3-Q8_0.gguf"
    ),
    os.path.expanduser(
        "~/.t3/userdata/speech/models/parakeet-unified-en-0.6b-Q8_0.gguf"
    ),
)
DEFAULT_MODEL_PATH = DEFAULT_MODEL_PATHS[0]
DEFAULT_VAD_PATH = os.path.expanduser(
    "~/.t3/userdata/speech/models/silero-vad-v6.2-F32.gguf"
)

# C ABI constants from transcribe-cpp v0.6.0 (header hash bbf5386cbd965136)
TRANSCRIBE_OK = 0
TRANSCRIBE_BACKEND_AUTO = 0
TRANSCRIBE_BACKEND_CPU = 1
TRANSCRIBE_BACKEND_VULKAN = 3
TRANSCRIBE_TASK_TRANSCRIBE = 0
TRANSCRIBE_TIMESTAMPS_NONE = 0

ERROR_RUNTIME_MISSING = (
    "transcribe-cpp runtime (libtranscribe.so) was not found; "
    "install T3 Code or set TRANSCRIBE_CPP_DIR"
)
ERROR_MODEL_MISSING = (
    "parakeet model file was not found; expected %s" % DEFAULT_MODEL_PATH
)


# -- ctypes struct definitions matching transcribe-cpp v0.6.0 ABI ----------

class TranscribeModelLoadParams(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("backend", ctypes.c_int),
        ("device", ctypes.c_void_p),
        ("no_mmap", ctypes.c_bool),
        ("metadata_only", ctypes.c_bool),
    ]


class TranscribeSessionParams(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("n_threads", ctypes.c_int),
        ("kv_type", ctypes.c_int),
        ("n_ctx", ctypes.c_int32),
    ]


class TranscribeRunParams(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("task", ctypes.c_int),
        ("timestamps", ctypes.c_int),
        ("pnc", ctypes.c_int),
        ("itn", ctypes.c_int),
        ("diarize", ctypes.c_int),
        ("language", ctypes.c_char_p),
        ("target_language", ctypes.c_char_p),
        ("keep_special_tags", ctypes.c_bool),
        ("family", ctypes.c_void_p),
        ("spec_k_drafts", ctypes.c_int32),
        ("vocabulary", ctypes.c_void_p),
        ("n_vocabulary", ctypes.c_int32),
        ("prompt", ctypes.c_char_p),
        ("prefix", ctypes.c_char_p),
        ("transcript_style", ctypes.c_int),
    ]


class TranscribeVadInfo(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("sample_rate", ctypes.c_int32),
        ("frame_samples", ctypes.c_int32),
    ]


class TranscribeVadSessionParams(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("n_threads", ctypes.c_int32),
    ]


class TranscribeVadParams(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("threshold", ctypes.c_double),
        ("neg_threshold", ctypes.c_double),
        ("min_speech_ms", ctypes.c_int32),
        ("min_silence_ms", ctypes.c_int32),
        ("speech_pad_ms", ctypes.c_int32),
        ("max_speech_ms", ctypes.c_int32),
    ]


class TranscribeVadResult(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("n_probs", ctypes.c_int32),
        ("first_frame", ctypes.c_int64),
        ("n_segments", ctypes.c_int32),
    ]


class TranscribeVadSegment(ctypes.Structure):
    _fields_ = [
        ("struct_size", ctypes.c_uint64),
        ("start_sample", ctypes.c_int64),
        ("end_sample", ctypes.c_int64),
    ]


def resolve_runtime_dir(explicit=""):
    """Locate the directory containing libtranscribe.so and ggml backends."""
    candidates = []
    if explicit:
        candidates.append(explicit)
    env_dir = os.environ.get("TRANSCRIBE_CPP_DIR", "").strip()
    if env_dir:
        candidates.append(env_dir)
    candidates.extend(DEFAULT_RUNTIME_DIRS)
    for directory in candidates:
        path = os.path.expanduser(directory)
        if os.path.isfile(os.path.join(path, "libtranscribe.so")):
            return path
    return ""


def resolve_model_path(explicit=""):
    """Locate the Parakeet GGUF model file (preferring multilingual v3 for EN+RU)."""
    candidates = []
    if explicit:
        candidates.append(explicit)
    env_path = os.environ.get("PARAKEET_MODEL_PATH", "").strip()
    if env_path:
        candidates.append(env_path)
    candidates.extend(DEFAULT_MODEL_PATHS)
    for candidate in candidates:
        path = os.path.expanduser(candidate)
        if os.path.isfile(path):
            return path
    return ""


def resolve_vad_path(explicit=""):
    """Locate the Silero VAD GGUF model file (optional)."""
    candidates = []
    if explicit:
        candidates.append(explicit)
    env_path = os.environ.get("SILERO_VAD_MODEL_PATH", "").strip()
    if env_path:
        candidates.append(env_path)
    candidates.append(DEFAULT_VAD_PATH)
    for candidate in candidates:
        path = os.path.expanduser(candidate)
        if os.path.isfile(path):
            return path
    return ""


def default_threads():
    cpus = os.cpu_count() or 2
    return min(cpus, max(2, cpus // 2))


def map_backend(device):
    """Map config device string onto transcribe-cpp backend enum."""
    dev = (device or "auto").strip().lower()
    if dev == "cpu":
        return TRANSCRIBE_BACKEND_CPU
    if dev == "vulkan":
        return TRANSCRIBE_BACKEND_VULKAN
    # "auto", "cuda", etc. -> AUTO picks Vulkan GPU if available, else CPU
    return TRANSCRIBE_BACKEND_AUTO


def _bind_library(lib):
    lib.transcribe_status_string.argtypes = [ctypes.c_int]
    lib.transcribe_status_string.restype = ctypes.c_char_p

    lib.transcribe_init_backends.argtypes = [ctypes.c_char_p]
    lib.transcribe_init_backends.restype = ctypes.c_int

    lib.transcribe_model_load_params_init.argtypes = [
        ctypes.POINTER(TranscribeModelLoadParams)
    ]
    lib.transcribe_model_load_file.argtypes = [
        ctypes.c_char_p,
        ctypes.POINTER(TranscribeModelLoadParams),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    lib.transcribe_model_load_file.restype = ctypes.c_int
    lib.transcribe_model_free.argtypes = [ctypes.c_void_p]
    lib.transcribe_model_backend.argtypes = [ctypes.c_void_p]
    lib.transcribe_model_backend.restype = ctypes.c_char_p
    lib.transcribe_model_arch_string.argtypes = [ctypes.c_void_p]
    lib.transcribe_model_arch_string.restype = ctypes.c_char_p

    lib.transcribe_session_params_init.argtypes = [
        ctypes.POINTER(TranscribeSessionParams)
    ]
    lib.transcribe_session_init.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(TranscribeSessionParams),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    lib.transcribe_session_init.restype = ctypes.c_int
    lib.transcribe_session_free.argtypes = [ctypes.c_void_p]

    lib.transcribe_run_params_init.argtypes = [ctypes.POINTER(TranscribeRunParams)]
    lib.transcribe_run.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(ctypes.c_float),
        ctypes.c_int,
        ctypes.POINTER(TranscribeRunParams),
    ]
    lib.transcribe_run.restype = ctypes.c_int

    lib.transcribe_full_text.argtypes = [ctypes.c_void_p]
    lib.transcribe_full_text.restype = ctypes.c_char_p
    lib.transcribe_detected_language.argtypes = [ctypes.c_void_p]
    lib.transcribe_detected_language.restype = ctypes.c_char_p

    # VAD bindings
    lib.transcribe_vad_info_init.argtypes = [ctypes.POINTER(TranscribeVadInfo)]
    lib.transcribe_vad_get_info.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(TranscribeVadInfo),
    ]
    lib.transcribe_vad_get_info.restype = ctypes.c_int
    lib.transcribe_vad_session_params_init.argtypes = [
        ctypes.POINTER(TranscribeVadSessionParams)
    ]
    lib.transcribe_vad_session_init.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(TranscribeVadSessionParams),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    lib.transcribe_vad_session_init.restype = ctypes.c_int
    lib.transcribe_vad_session_free.argtypes = [ctypes.c_void_p]
    lib.transcribe_vad_params_init.argtypes = [ctypes.POINTER(TranscribeVadParams)]
    lib.transcribe_vad_run.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(ctypes.c_float),
        ctypes.c_int,
        ctypes.POINTER(TranscribeVadParams),
    ]
    lib.transcribe_vad_run.restype = ctypes.c_int
    lib.transcribe_vad_result_init.argtypes = [ctypes.POINTER(TranscribeVadResult)]
    lib.transcribe_vad_get_result.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(TranscribeVadResult),
    ]
    lib.transcribe_vad_get_result.restype = ctypes.c_int
    lib.transcribe_vad_segment_init.argtypes = [ctypes.POINTER(TranscribeVadSegment)]
    lib.transcribe_vad_get_segment.argtypes = [
        ctypes.c_void_p,
        ctypes.c_int,
        ctypes.POINTER(TranscribeVadSegment),
    ]
    lib.transcribe_vad_get_segment.restype = ctypes.c_int


def _status_text(lib, code):
    raw = lib.transcribe_status_string(code)
    return raw.decode("utf-8", "replace") if raw else ("status %d" % code)


class TranscribeEngine:
    """Thin lifecycle wrapper around libtranscribe.so ASR + optional Silero VAD."""

    def __init__(self, runtime_dir, model_path, vad_path="", device="auto",
                 n_threads=0, log_fn=None):
        self._log = log_fn or (lambda msg: print(msg, file=sys.stderr, flush=True))
        lib_path = os.path.join(runtime_dir, "libtranscribe.so")
        self.lib = ctypes.CDLL(lib_path)
        _bind_library(self.lib)

        st = self.lib.transcribe_init_backends(runtime_dir.encode("utf-8"))
        if st != TRANSCRIBE_OK:
            raise RuntimeError(
                "transcribe_init_backends failed: %s" % _status_text(self.lib, st)
            )

        self.model = ctypes.c_void_p()
        self.session = ctypes.c_void_p()
        self.vad_model = ctypes.c_void_p()
        self.vad_session = ctypes.c_void_p()
        self.backend_name = "cpu"
        self.arch_name = ""
        self.model_path = model_path
        self.is_multilingual = "unified-en" not in os.path.basename(model_path).lower()

        threads = n_threads if n_threads and n_threads > 0 else default_threads()
        requested = map_backend(device)
        attempts = [requested]
        if requested != TRANSCRIBE_BACKEND_CPU:
            attempts.append(TRANSCRIBE_BACKEND_CPU)

        last_err = None
        for backend in attempts:
            lp = TranscribeModelLoadParams()
            self.lib.transcribe_model_load_params_init(ctypes.byref(lp))
            lp.backend = backend
            model_ptr = ctypes.c_void_p()
            st = self.lib.transcribe_model_load_file(
                model_path.encode("utf-8"),
                ctypes.byref(lp),
                ctypes.byref(model_ptr),
            )
            if st == TRANSCRIBE_OK and model_ptr:
                self.model = model_ptr
                raw_backend = self.lib.transcribe_model_backend(self.model)
                self.backend_name = (
                    raw_backend.decode("utf-8", "replace") if raw_backend else "unknown"
                )
                raw_arch = self.lib.transcribe_model_arch_string(self.model)
                self.arch_name = (
                    raw_arch.decode("utf-8", "replace") if raw_arch else ""
                )
                if backend != requested:
                    self._log(
                        "stt: parakeet fell back to backend=%s" % self.backend_name
                    )
                break
            last_err = _status_text(self.lib, st)

        if not self.model:
            raise RuntimeError(
                "could not load parakeet model '%s': %s" % (model_path, last_err)
            )

        sp = TranscribeSessionParams()
        self.lib.transcribe_session_params_init(ctypes.byref(sp))
        sp.n_threads = threads
        st = self.lib.transcribe_session_init(
            self.model, ctypes.byref(sp), ctypes.byref(self.session)
        )
        if st != TRANSCRIBE_OK or not self.session:
            self.close()
            raise RuntimeError(
                "could not create parakeet session: %s" % _status_text(self.lib, st)
            )

        # Optional Silero VAD on CPU so it consumes no GPU VRAM.
        if vad_path and os.path.isfile(vad_path):
            vlp = TranscribeModelLoadParams()
            self.lib.transcribe_model_load_params_init(ctypes.byref(vlp))
            vlp.backend = TRANSCRIBE_BACKEND_CPU
            vmodel = ctypes.c_void_p()
            st = self.lib.transcribe_model_load_file(
                vad_path.encode("utf-8"),
                ctypes.byref(vlp),
                ctypes.byref(vmodel),
            )
            if st == TRANSCRIBE_OK and vmodel:
                self.vad_model = vmodel
                vsp = TranscribeVadSessionParams()
                self.lib.transcribe_vad_session_params_init(ctypes.byref(vsp))
                vsp.n_threads = 1
                vsession = ctypes.c_void_p()
                st = self.lib.transcribe_vad_session_init(
                    self.vad_model, ctypes.byref(vsp), ctypes.byref(vsession)
                )
                if st == TRANSCRIBE_OK and vsession:
                    self.vad_session = vsession
                else:
                    self._log("stt: silero VAD session unavailable; using raw audio")
                    self.lib.transcribe_model_free(self.vad_model)
                    self.vad_model = ctypes.c_void_p()
            else:
                self._log("stt: silero VAD model unavailable; using raw audio")

    def filter_silence(self, samples):
        """Use Silero VAD to extract speech segments concatenated together.

        Returns the original array when Silero is unavailable or if VAD fails.
        Returns an empty array when Silero ran cleanly and detected no speech.
        """
        import numpy as np

        if not self.vad_session or samples.size == 0:
            return samples
        arr = np.ascontiguousarray(samples, dtype=np.float32)
        ptr = arr.ctypes.data_as(ctypes.POINTER(ctypes.c_float))
        vp = TranscribeVadParams()
        self.lib.transcribe_vad_params_init(ctypes.byref(vp))
        vp.threshold = 0.25
        vp.neg_threshold = 0.15
        vp.min_speech_ms = 80
        vp.min_silence_ms = 250
        vp.speech_pad_ms = 200

        st = self.lib.transcribe_vad_run(self.vad_session, ptr, int(arr.size), ctypes.byref(vp))
        if st != TRANSCRIBE_OK:
            return arr

        result = TranscribeVadResult()
        self.lib.transcribe_vad_result_init(ctypes.byref(result))
        st = self.lib.transcribe_vad_get_result(self.vad_session, ctypes.byref(result))
        if st != TRANSCRIBE_OK:
            return arr

        if result.n_segments <= 0:
            return np.zeros(0, dtype=np.float32)

        parts = []
        seg = TranscribeVadSegment()
        for idx in range(result.n_segments):
            self.lib.transcribe_vad_segment_init(ctypes.byref(seg))
            if self.lib.transcribe_vad_get_segment(self.vad_session, idx, ctypes.byref(seg)) != TRANSCRIBE_OK:
                continue
            start = max(0, int(seg.start_sample))
            end = min(int(arr.size), int(seg.end_sample))
            if end > start:
                parts.append(arr[start:end])

        if not parts:
            return np.zeros(0, dtype=np.float32)
        return parts[0] if len(parts) == 1 else np.concatenate(parts)

    def transcribe(self, samples, language="en", use_vad=True):
        """Transcribe float32 mono 16 kHz PCM samples.

        Returns (text, detected_language).
        """
        import numpy as np

        arr = np.ascontiguousarray(samples, dtype=np.float32)
        if arr.size == 0:
            return "", ("" if language == "auto" else (language or ""))

        if use_vad and self.vad_session:
            arr = self.filter_silence(arr)
            if arr.size == 0:
                return "", ("" if language == "auto" else (language or ""))

        # Pad very short slices to 1.0 s: libtranscribe.so on Vulkan can stall
        # heavily on tiny encoder extents (e.g. 0.3-0.5 s).
        if arr.size < SAMPLE_RATE:
            arr = np.pad(arr, (0, SAMPLE_RATE - arr.size))

        # Gently normalize quiet mic captures (e.g. 40% input gain) without
        # boosting pure silence/noise floors.
        peak = float(np.max(np.abs(arr))) if arr.size else 0.0
        if 0.015 < peak < 0.25:
            gain = min(10.0, 0.5 / peak)
            arr = arr * gain

        ptr = arr.ctypes.data_as(ctypes.POINTER(ctypes.c_float))
        rp = TranscribeRunParams()
        self.lib.transcribe_run_params_init(ctypes.byref(rp))
        rp.task = TRANSCRIBE_TASK_TRANSCRIBE
        rp.timestamps = TRANSCRIBE_TIMESTAMPS_NONE

        lang = (language or "").strip().lower()
        if lang and lang != "auto":
            rp.language = lang.encode("utf-8")
        elif self.is_multilingual:
            # Let multilingual Parakeet (e.g. tdt-0.6b-v3) auto-detect EN/RU/etc.
            rp.language = None
        else:
            rp.language = b"en"

        st = self.lib.transcribe_run(self.session, ptr, int(arr.size), ctypes.byref(rp))
        if st != TRANSCRIBE_OK:
            raise RuntimeError(
                "transcribe_run failed: %s" % _status_text(self.lib, st)
            )

        raw_text = self.lib.transcribe_full_text(self.session)
        text = raw_text.decode("utf-8", "replace").strip() if raw_text else ""

        raw_lang = self.lib.transcribe_detected_language(self.session)
        detected = raw_lang.decode("utf-8", "replace").strip() if raw_lang else ""
        if not detected:
            detected = "" if (self.is_multilingual and lang in ("", "auto")) else (lang if lang not in ("", "auto") else "en")

        return text, detected

    def close(self):
        if getattr(self, "vad_session", None):
            self.lib.transcribe_vad_session_free(self.vad_session)
            self.vad_session = ctypes.c_void_p()
        if getattr(self, "vad_model", None):
            self.lib.transcribe_model_free(self.vad_model)
            self.vad_model = ctypes.c_void_p()
        if getattr(self, "session", None):
            self.lib.transcribe_session_free(self.session)
            self.session = ctypes.c_void_p()
        if getattr(self, "model", None):
            self.lib.transcribe_model_free(self.model)
            self.model = ctypes.c_void_p()


def open_engine(model_path="", vad_path="", runtime_dir="", device="auto",
                emit_error_fn=None, log_fn=None):
    """Resolve paths and instantiate TranscribeEngine, exiting JSON on errors."""
    def fail(msg, code=2):
        if emit_error_fn is not None:
            emit_error_fn(msg, code)
        raise RuntimeError(msg)

    rt_dir = resolve_runtime_dir(runtime_dir)
    if not rt_dir:
        fail(ERROR_RUNTIME_MISSING, 2)

    m_path = resolve_model_path(model_path)
    if not m_path:
        fail(
            "parakeet model file was not found (checked '%s' and '%s')"
            % (model_path or DEFAULT_MODEL_PATH, DEFAULT_MODEL_PATH),
            2,
        )

    v_path = resolve_vad_path(vad_path)
    try:
        return TranscribeEngine(rt_dir, m_path, v_path, device=device, log_fn=log_fn)
    except Exception as exc:
        fail("could not initialize parakeet engine: %s" % exc, 2)


def transcribe_audio(path, language="en", device="auto", model_path="",
                     vad_path="", runtime_dir="", helpers=None):
    """Transcribe an audio file and return the end4-pC JSON result payload."""
    load_audio = helpers["load_audio"]
    emit_error = helpers["emit_error"]
    log = helpers["log"]

    samples = load_audio(path)
    if samples is None:
        emit_error("could not decode audio file '%s'" % path)
    if len(samples) == 0:
        emit_error("audio file '%s' contains no samples" % path)

    started = time.monotonic()
    engine = open_engine(
        model_path=model_path,
        vad_path=vad_path,
        runtime_dir=runtime_dir,
        device=device,
        emit_error_fn=emit_error,
        log_fn=log,
    )
    try:
        text, detected = engine.transcribe(samples, language=language, use_vad=True)
        backend = engine.backend_name
    except Exception as exc:
        emit_error("parakeet transcription failed: %s" % exc)
    finally:
        engine.close()

    duration = max(round(float(len(samples)) / SAMPLE_RATE, 3), round(time.monotonic() - started, 3))
    return {
        "text": text,
        "language": detected,
        "duration": duration,
        "device": backend,
    }


def stream_audio(args, helpers):
    """Dictate live with Parakeet + Silero VAD silence filtering.

    Emits the exact same JSON-lines protocol as stt.py's Whisper streamer:
      {"type": "segment", "text": "...", "language": "en"}
      {"type": "result", "text": "...", "language": "en", "duration": ..., "device": ..., "segments": ...}
    """
    import numpy as np

    load_audio = helpers["load_audio"]
    emit_error = helpers["emit_error"]
    log = helpers["log"]
    start_recorder = helpers["start_recorder"]
    stop_recorder = helpers["stop_recorder"]
    pump_recorder = helpers["pump_recorder"]
    AudioBuffer = helpers["AudioBuffer"]
    stop_requested = helpers["stop_requested"]

    started = time.monotonic()
    deadline = started + args.max_seconds if args.max_seconds and args.max_seconds > 0 else None

    recorder = None
    recorder_stderr = None
    buffer = None
    reader = None

    if args.audio:
        samples = load_audio(args.audio)
        if samples is None:
            emit_error("could not decode audio file '%s'" % args.audio)
        audio_duration = float(samples.size) / SAMPLE_RATE
    else:
        audio_duration = 0.0
        recorder, recorder_stderr = start_recorder(args.source_target)
        buffer = AudioBuffer()
        reader = threading.Thread(target=pump_recorder, args=(recorder, buffer), daemon=True)
        reader.start()

    engine = open_engine(
        model_path=getattr(args, "model_path", ""),
        vad_path=getattr(args, "vad_model_path", ""),
        runtime_dir=getattr(args, "runtime_dir", ""),
        device=args.device,
        emit_error_fn=emit_error,
        log_fn=log,
    )

    silence_frames_needed = max(1, int(round(args.silence_ms / FRAME_MS)))
    min_speech_frames = max(1, int(round(args.min_speech_ms / FRAME_MS)))
    pad_samples = max(0, int(round(args.pad_ms * SAMPLE_RATE / 1000)))
    max_window_samples = max(SAMPLE_RATE, int(round(args.window_max_seconds * SAMPLE_RATE)))

    frames = []
    pending_len = 0
    byte_carry = b""
    # Skip only a brief 0.1 s guard on live mic capture (the earlier 1.0 peak
    # was actually pw-record writing big-endian .au without --raw).
    startup_skip_samples = 0 if args.audio else int(SAMPLE_RATE * 0.1)
    noise_floor = 0.005
    speech_seen = False
    silence_run = 0
    speech_frames = 0
    peak_energy = 0.0
    voice_frames = 0
    last_voice_sample = 0
    full_text = []
    segment_count = 0
    detected_language = (
        args.language
        if args.language not in ("", "auto")
        else ("" if engine.is_multilingual else "en")
    )

    def pending_array():
        if not frames:
            return np.zeros(0, dtype=np.float32)
        if len(frames) == 1:
            return frames[0]
        return np.concatenate(frames)

    def emit_segment(text, language):
        nonlocal segment_count, detected_language
        text = (text or "").strip()
        if not text:
            return
        if language:
            detected_language = language
        segment_count += 1
        full_text.append(text)
        sys.stdout.write(
            json.dumps(
                {
                    "type": "segment",
                    "text": text,
                    "language": detected_language,
                }
            )
            + "\n"
        )
        sys.stdout.flush()

    def commit(upto):
        nonlocal frames, pending_len, speech_seen, silence_run, speech_frames
        nonlocal last_voice_sample
        cut = max(0, min(int(upto), pending_len))
        if cut == 0:
            return
        audio = pending_array()
        chunk = audio[:cut]
        try:
            # Energy VAD already segmented this slice; skip the second Silero
            # pass so quiet/room-mixed speech is never dropped to 0 segments.
            slice_peak = float(np.max(np.abs(chunk))) if chunk.size else 0.0
            slice_rms = float(np.sqrt(np.mean(chunk * chunk))) if chunk.size else 0.0
            text, lang = engine.transcribe(chunk, language=args.language, use_vad=False)
            log(
                "stt: parakeet slice len=%.2fs peak=%.4f rms=%.5f -> %r"
                % (chunk.size / SAMPLE_RATE, slice_peak, slice_rms, text)
            )
            emit_segment(text, lang)
        except Exception as exc:
            log("stt: parakeet could not transcribe a phrase: %s" % exc)
        remainder = audio[cut:]
        frames = [remainder] if remainder.size else []
        pending_len = int(remainder.size)
        last_voice_sample = max(0, last_voice_sample - cut)
        speech_seen = False
        silence_run = 0
        speech_frames = 0

    def handle_frame(frame):
        nonlocal pending_len, noise_floor, speech_seen, silence_run
        nonlocal speech_frames, last_voice_sample, peak_energy, voice_frames
        nonlocal startup_skip_samples
        if frame.size == 0:
            return
        if startup_skip_samples > 0:
            if frame.size <= startup_skip_samples:
                startup_skip_samples -= int(frame.size)
                return
            frame = frame[startup_skip_samples:]
            startup_skip_samples = 0
        frames.append(frame)
        pending_len += int(frame.size)

        energy = float(np.sqrt(np.mean(frame * frame)))
        peak_energy = max(peak_energy, energy)
        is_voice = energy > max(0.008, noise_floor * 2.5)
        if not is_voice:
            noise_floor = min(0.025, noise_floor * 0.995 + energy * 0.005)

        if is_voice:
            speech_seen = True
            speech_frames += 1
            voice_frames += 1
            silence_run = 0
            last_voice_sample = pending_len
        elif speech_seen:
            silence_run += 1
            if silence_run >= silence_frames_needed and speech_frames >= min_speech_frames:
                commit(min(last_voice_sample + pad_samples, pending_len))
                return

        if speech_seen and pending_len >= max_window_samples:
            commit(min(last_voice_sample + pad_samples, pending_len))
            return

        if not speech_seen and pending_len > 3 * SAMPLE_RATE:
            audio = pending_array()[-SAMPLE_RATE:]
            frames.clear()
            frames.append(audio)
            pending_len = int(audio.size)
            last_voice_sample = 0

    def feed_bytes(data):
        nonlocal byte_carry
        data = byte_carry + data
        usable = len(data) - (len(data) % FRAME_BYTES)
        byte_carry = data[usable:]
        if usable <= 0:
            return
        samples_arr = np.frombuffer(data[:usable], dtype="<i2").astype(np.float32) / 32768.0
        for start in range(0, samples_arr.size, FRAME_SAMPLES):
            handle_frame(samples_arr[start:start + FRAME_SAMPLES])

    reason = "finished"
    try:
        if args.audio:
            for start in range(0, samples.size, FRAME_SAMPLES):
                handle_frame(samples[start:start + FRAME_SAMPLES])
        else:
            while True:
                feed_bytes(buffer.take())
                if buffer.finished():
                    reason = "recorder-exited"
                    break
                if stop_requested(args.stop_file):
                    reason = "stop-file"
                    break
                if deadline is not None and time.monotonic() >= deadline:
                    reason = "max-seconds"
                    break
                time.sleep(0.05)
            stop_recorder(recorder)
            reader.join(timeout=2)
            feed_bytes(buffer.take())
            if buffer.error() is not None:
                log("stt: recorder read failed: %s" % buffer.error())
            try:
                if recorder_stderr is not None:
                    recorder_stderr.close()
            except OSError:
                pass
            audio_duration = time.monotonic() - started

        if speech_seen and pending_len > 0:
            commit(min(last_voice_sample + pad_samples, pending_len))

        backend = engine.backend_name
    finally:
        engine.close()

    log("stt: parakeet live dictation stopped (%s)" % reason)
    log(
        "stt: stream stats engine=parakeet backend=%s peak=%.4f voice_frames=%d"
        " segments=%d noise_floor=%.4f"
        % (backend, peak_energy, voice_frames, segment_count, noise_floor)
    )
    text = " ".join(part for part in full_text if part).strip()
    return {
        "type": "result",
        "text": text,
        "language": detected_language,
        "duration": round(float(audio_duration), 3),
        "device": backend,
        "segments": segment_count,
    }
