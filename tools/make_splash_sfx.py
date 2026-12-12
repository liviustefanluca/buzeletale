#!/usr/bin/env python3
"""Build the splash screen sound for BuzeleTale: a soft heartbeat, one long "mmmm-uah" kiss,
and a little shimmer when the wordmark appears.

The kiss is a real recording: "mmkiss.ogg" by DeLiteMia on Freesound
(https://freesound.org/s/393932/), CC0 1.0 (public domain, no attribution required).
Its HQ preview is kept at tools/assets/freesound-393932-mmkiss-cc0.mp3. Only the first kiss
of the clip is used. Everything else here is synthesized.

The cue times must match `SplashTimeline` in BuzeleTale/Features/Splash/SplashView.swift.

Needs: python3 (stdlib only), ffmpeg at /opt/homebrew/bin/ffmpeg.
Output: BuzeleTale/Resources/Sounds/splash-smooch.m4a

Usage: python3 tools/make_splash_sfx.py
"""

import array
import math
import os
import random
import subprocess
import sys
import tempfile
import wave

FFMPEG = "/opt/homebrew/bin/ffmpeg"
SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KISS_SRC = os.path.join(ROOT, "tools", "assets", "freesound-393932-mmkiss-cc0.mp3")
OUT = os.path.join(ROOT, "BuzeleTale", "Resources", "Sounds", "splash-smooch.m4a")

# Cue times in seconds. Keep in sync with SplashTimeline (Swift).
HEARTBEAT = 0.05
SMACK = 1.16          # the "uah" release
WORDMARK_IN = 1.62
LENGTH = 2.9

# The first kiss in the source clip: hum starts ~0.04 s, release peaks ~0.56 s, tail ends ~1.0 s.
KISS_FROM, KISS_TO, KISS_RELEASE = 0.0, 1.0, 0.56

rng = random.Random(7)


def run(cmd):
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        sys.stderr.write(r.stderr.decode("utf-8", "replace"))
        raise SystemExit("command failed: " + " ".join(cmd))


def buf(seconds):
    return [0.0] * int(seconds * SR)


def add(dst, src, at, gain=1.0):
    start = int(at * SR)
    for i, s in enumerate(src):
        j = start + i
        if 0 <= j < len(dst):
            dst[j] += s * gain


def load_kiss(tmp):
    """Decode the CC0 clip to mono and cut the first kiss, with a short fade at both ends."""
    wav = os.path.join(tmp, "kiss.wav")
    run([FFMPEG, "-y", "-loglevel", "error", "-i", KISS_SRC, "-ss", str(KISS_FROM), "-to", str(KISS_TO),
         "-ac", "1", "-ar", str(SR), "-sample_fmt", "s16", wav])
    with wave.open(wav, "rb") as w:
        data = array.array("h")
        data.frombytes(w.readframes(w.getnframes()))
        if sys.byteorder == "big":
            data.byteswap()
    s = [x / 32768.0 for x in data]
    peak = max(1e-9, max(abs(x) for x in s))
    s = [x / peak for x in s]
    fin, fout = int(0.01 * SR), int(0.12 * SR)
    for i in range(min(fin, len(s))):
        s[i] *= i / fin
    for i in range(min(fout, len(s))):
        s[-1 - i] *= i / fout
    return s


def heartbeat():
    """One soft lub-dub."""
    out = buf(0.5)
    for at, f0, g in [(0.0, 70, 1.0), (0.13, 60, 0.6)]:
        n = int(0.22 * SR)
        ph = 0.0
        tone = []
        for i in range(n):
            e = min(1.0, i / (0.004 * SR)) * math.exp(-i / (0.05 * SR))
            f = f0 * (1.6 - 0.6 * min(1.0, i / (0.04 * SR)))
            ph += 2 * math.pi * f / SR
            tone.append(math.sin(ph) * e)
        add(out, tone, at, g)
    return out


def shimmer():
    """A few soft high pings."""
    out = buf(1.2)
    for _ in range(9):
        f = rng.uniform(2400, 4800)
        at = rng.uniform(0.0, 0.6)
        n = int(0.25 * SR)
        ph = 0.0
        ping = []
        for i in range(n):
            ph += 2 * math.pi * f / SR
            ping.append(math.sin(ph) * math.exp(-i / (0.07 * SR)))
        add(out, ping, at, 0.05)
    return out


def main():
    with tempfile.TemporaryDirectory() as tmp:
        mix = buf(LENGTH)
        add(mix, heartbeat(), HEARTBEAT, 0.35)
        add(mix, load_kiss(tmp), SMACK - (KISS_RELEASE - KISS_FROM), 0.9)
        add(mix, shimmer(), WORDMARK_IN, 1.0)

        fade = int(0.25 * SR)
        for i in range(len(mix)):
            k = len(mix) - i
            if k < fade:
                mix[i] *= k / fade
        peak = max(abs(s) for s in mix)
        scale = 0.9 / peak
        data = array.array("h", (int(max(-1.0, min(1.0, s * scale)) * 32767) for s in mix))
        if sys.byteorder == "big":
            data.byteswap()

        os.makedirs(os.path.dirname(OUT), exist_ok=True)
        wav = os.path.join(tmp, "splash.wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(data.tobytes())
        run([FFMPEG, "-y", "-loglevel", "error", "-i", wav, "-c:a", "aac", "-b:a", "160k", OUT])
    print("wrote", OUT)


if __name__ == "__main__":
    main()
