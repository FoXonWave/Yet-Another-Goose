#!/usr/bin/env python3
"""Rebuild optional bundled real-goose sound effects from public CC0 previews.

The application never fetches audio at runtime: its WAV assets are committed.
Run this script only to reproduce those assets (requires ffmpeg and network).
See Resources/SOUND_CREDITS.md for authors, source pages and licensing.
"""
from __future__ import annotations

import hashlib
import math
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import urllib.request
import wave

OUT = Path(__file__).resolve().parent / "Resources"
SAMPLE_RATE = 24_000
SOURCES = {
    "honk": {
        # el_boss — isolated real goose trumpet (CC0 1.0).
        "url": "https://cdn.freesound.org/previews/740/740197_9129912-hq.mp3",
        "sha256": "a7f8e23d6e24627c8bf2991ee61ee02951913648b710713cdad185adf6e7d9b2",
        "start": 0.012,
        "end": 0.524,
        "fade_in": 0.010,
        "fade_out": 0.035,
        "rms_dbfs": -11.5,
    },
    "quack": {
        # TheKingOfGeeks360 — close female brown Chinese goose call (CC0 1.0).
        "url": "https://cdn.freesound.org/previews/829/829858_15895934-hq.mp3",
        "sha256": "236ddc39a8fc20421963f61b053346196c6cbedea38020865d25d5674da74871",
        "start": 0.185,
        "end": 0.485,
        "fade_in": 0.008,
        "fade_out": 0.038,
        "rms_dbfs": -12.5,
    },
}


def decode(source: Path, destination: Path, spec: dict) -> None:
    duration = spec["end"] - spec["start"]
    filters = ",".join(
        (
            f"atrim=start={spec['start']}:end={spec['end']}",
            "asetpts=PTS-STARTPTS",
            "highpass=f=90",
            "lowpass=f=8000",
            "acompressor=threshold=0.10:ratio=3:attack=2:release=35:makeup=1",
            f"afade=t=in:d={spec['fade_in']}",
            f"afade=t=out:st={duration - spec['fade_out']:.6f}:d={spec['fade_out']}",
        )
    )
    subprocess.run(
        [
            "ffmpeg", "-nostdin", "-v", "error", "-y", "-i", str(source),
            "-af", filters, "-ac", "1", "-ar", str(SAMPLE_RATE),
            "-c:a", "pcm_s16le", str(destination),
        ],
        check=True,
    )


def normalize(filtered: Path, output: Path, rms_target: float) -> tuple[float, float]:
    with wave.open(str(filtered), "rb") as reader:
        if (reader.getnchannels(), reader.getsampwidth(), reader.getframerate()) != (1, 2, SAMPLE_RATE):
            raise ValueError("Unexpected intermediate audio format")
        samples = struct.unpack(f"<{reader.getnframes()}h", reader.readframes(reader.getnframes()))
    signal = [sample / 32768.0 for sample in samples]
    if not signal or max(map(abs, signal)) < 0.005:
        raise ValueError("Unexpected empty/inaudible source")
    # Soft peak cap retains the natural rasp without clipping. The previous
    # procedural clips peaked around -3.3 dBFS; the replacement remains in the
    # same comfortable range while preserving the runtime volume slider.
    cap = 10 ** (-2.8 / 20)
    target = 10 ** (rms_target / 20)

    def limited(gain: float) -> list[float]:
        return [cap * math.tanh(value * gain / cap) for value in signal]

    def rms(values: list[float]) -> float:
        return math.sqrt(sum(value * value for value in values) / len(values))

    lo, hi = 0.0, 96.0
    for _ in range(27):
        mid = (lo + hi) / 2
        if rms(limited(mid)) < target:
            lo = mid
        else:
            hi = mid
    result = limited((lo + hi) / 2)
    with wave.open(str(output), "wb") as writer:
        writer.setnchannels(1)
        writer.setsampwidth(2)
        writer.setframerate(SAMPLE_RATE)
        writer.writeframes(struct.pack(f"<{len(result)}h", *(round(v * 32767) for v in result)))
    return 20 * math.log10(rms(result)), 20 * math.log10(max(map(abs, result)))


def main() -> None:
    if shutil.which("ffmpeg") is None:
        raise SystemExit("ffmpeg is required to regenerate WAV assets")
    OUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="real-goose-audio-") as directory:
        work = Path(directory)
        generated: list[Path] = []
        for name, spec in SOURCES.items():
            source = work / f"{name}.mp3"
            request = urllib.request.Request(spec["url"], headers={"User-Agent": "Yet Another Goose asset builder"})
            with urllib.request.urlopen(request, timeout=30) as response:
                content = response.read(1024 * 1024 + 1)
            if len(content) > 1024 * 1024 or hashlib.sha256(content).hexdigest() != spec["sha256"]:
                raise ValueError(f"{name}: public recording changed; verify its source/license before using it")
            source.write_bytes(content)
            filtered = work / f"{name}-filtered.wav"
            output = work / f"{name}.wav"
            decode(source, filtered, spec)
            rms, peak = normalize(filtered, output, spec["rms_dbfs"])
            generated.append(output)
            print(f"{name}: real recording, {spec['end'] - spec['start']:.3f}s, RMS {rms:.1f} dBFS, peak {peak:.1f} dBFS")
        # Keep prior assets intact if a source or decoding step fails.
        for output in generated:
            destination = OUT / output.name
            tmp = destination.with_suffix(".wav.tmp")
            shutil.copyfile(output, tmp)
            tmp.replace(destination)


if __name__ == "__main__":
    main()
