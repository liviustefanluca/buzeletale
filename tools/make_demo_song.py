#!/usr/bin/env python3
"""Generate the two bundled demo songs for BuzeleTale.

Original lyrics, sung (well, spoken on the beat) by the macOS Romanian voice "Ioana",
over a small beat synthesized here. Every word is synthesized on its own and dropped
on the beat grid, so the LRC word times are exact.

Needs: python3 (stdlib only), `say` (macOS), ffmpeg at /opt/homebrew/bin/ffmpeg.

Output (into BuzeleTale/Resources/Songs/):
    <id>.m4a          full mix (AAC)
    <id>-vocal.m4a    vocal only (AAC)
    <id>.lrc          enhanced (word-level) LRC
    song-<id>.json    manifest read by SongLibrary

Usage: python3 tools/make_demo_song.py
"""

import array
import json
import math
import os
import random
import shutil
import subprocess
import sys
import tempfile
import wave

FFMPEG = "/opt/homebrew/bin/ffmpeg"
VOICE = "Ioana"
SR = 44100

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "BuzeleTale", "Resources", "Songs")

# Lyrics: each line is a list of (word, beats). "-" is a rest.
# Lines are placed back to back starting at `first_beat`.
SONGS = [
    {
        "id": "demo-buzele",
        "title": "Buzele Tale (demo)",
        "artist": "BuzeleTale Crew",
        "bpm": 100,
        "total_beats": 50,          # 30.0 s
        "first_beat": 8,            # first word at 4.8 s
        "take_start_beat": 7,       # take starts 1 beat before the first word (4.2 s)
        "rate": 200,                # say words per minute
        "coverHex": "#FF2D6F",
        "chords": [57, 53, 48, 55],  # A, F, C, G (MIDI roots, one per bar)
        "minor_first": True,
        "lines": [
            [("Buzele", 1), ("tale", 1), ("bat", 1), ("ca", 0.5), ("o", 0.5), ("tobă", 1), ("bum", 1), ("bum", 1), ("-", 1)],
            [("Mamă", 1), ("ce", 1), ("ritm", 1), ("nu", 1), ("mă", 0.5), ("opresc", 1.5), ("-", 2)],
            [("Unu", 1), ("doi", 1), ("gura", 1), ("mare", 1), ("hai", 1), ("la", 1), ("dans", 1), ("-", 1)],
            [("Pupă", 1), ("luna", 1), ("până", 1), ("mâine", 1), ("dimineață", 2), ("-", 2)],
            [("Buze", 1), ("tale", 1), ("bum", 1), ("-", 1)],
        ],
    },
    {
        "id": "demo-lent",
        "title": "Încet, pe buze (demo)",
        "artist": "BuzeleTale Crew",
        "bpm": 80,
        "total_beats": 40,          # 30.0 s
        "first_beat": 5,            # first word at 3.75 s (pickup into bar 2)
        "take_start_beat": 4,       # take starts at 3.0 s
        "rate": 165,
        "coverHex": "#3DE0FF",
        "chords": [48, 57, 53, 55],  # C, Am, F, G
        "minor_first": False,
        "lines": [
            [("Încet", 1.5), ("pe", 0.5), ("buze", 2), ("port", 1), ("un", 1), ("dor", 1), ("-", 1)],
            [("Ochii", 1), ("tăi", 1), ("mă", 0.5), ("poartă", 1.5), ("în", 1), ("zbor", 2), ("-", 1)],
            [("Murmur", 1.5), ("o", 0.5), ("melodie", 2), ("mică", 2), ("-", 2)],
            [("Umbra", 1), ("lunii", 1), ("ușor", 2), ("ușor", 2), ("-", 2)],
        ],
    },
]


# ---------------------------------------------------------------- audio helpers

def run(cmd):
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        sys.stderr.write(r.stderr.decode("utf-8", "replace"))
        raise SystemExit("command failed: " + " ".join(cmd))


def read_wav_mono(path):
    with wave.open(path, "rb") as w:
        assert w.getsampwidth() == 2 and w.getnchannels() == 1
        data = array.array("h")
        data.frombytes(w.readframes(w.getnframes()))
        if sys.byteorder == "big":
            data.byteswap()
    return [s / 32768.0 for s in data]


def write_wav_mono(path, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.89 / peak if peak > 0.89 else 1.0
    data = array.array("h", (int(max(-1.0, min(1.0, s * scale)) * 32767) for s in samples))
    if sys.byteorder == "big":
        data.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def synth_word(text, rate, tmp):
    """Return trimmed mono samples of `text` spoken by Ioana at SR."""
    aiff = os.path.join(tmp, "w.aiff")
    wav = os.path.join(tmp, "w.wav")
    run(["say", "-v", VOICE, "-r", str(rate), "-o", aiff, text])
    run([FFMPEG, "-y", "-loglevel", "error", "-i", aiff, "-ac", "1", "-ar", str(SR), "-sample_fmt", "s16", wav])
    s = read_wav_mono(wav)
    # Trim silence with a small threshold on a 5 ms window.
    win = int(SR * 0.005)
    thr = 0.02
    def loud(i):
        seg = s[i:i + win]
        return seg and max(abs(x) for x in seg) > thr
    a = 0
    while a < len(s) and not loud(a):
        a += win
    b = len(s)
    while b > a and not loud(max(a, b - win)):
        b -= win
    s = s[max(0, a - win):min(len(s), b + win)]
    # Short fades to avoid clicks.
    f = min(len(s) // 4, int(SR * 0.008))
    for i in range(f):
        g = i / f
        s[i] *= g
        s[-1 - i] *= g
    return s


def fit_word(text, slot, rate, tmp):
    """Synthesize, speeding up until the word fits in `slot` seconds (with a small gap)."""
    limit = slot * 0.92
    r = rate
    s = synth_word(text, r, tmp)
    while len(s) / SR > limit and r < rate * 1.8:
        r = int(r * 1.15)
        s = synth_word(text, r, tmp)
    if len(s) / SR > limit:
        n = int(limit * SR)
        s = s[:n]
        f = int(SR * 0.03)
        for i in range(min(f, n)):
            s[n - 1 - i] *= i / f
    return s


def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def add(buf, start, samples, gain=1.0):
    i0 = int(start * SR)
    n = min(len(samples), len(buf) - i0)
    for i in range(max(0, n)):
        buf[i0 + i] += samples[i] * gain


def kick():
    n = int(SR * 0.35)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 45 + 110 * math.exp(-t * 30)
        ph += 2 * math.pi * f / SR
        out.append(math.sin(ph) * math.exp(-t * 9))
    return out


def hat(rng):
    n = int(SR * 0.06)
    out = []
    prev = 0.0
    for i in range(n):
        x = rng.uniform(-1, 1)
        out.append((x - prev) * 0.5 * math.exp(-i / SR * 60))
        prev = x
    return out


def clap(rng):
    n = int(SR * 0.18)
    out = []
    prev = 0.0
    for i in range(n):
        t = i / SR
        x = rng.uniform(-1, 1)
        hp = x - prev * 0.6
        prev = x
        env = math.exp(-t * 22) + (0.6 * math.exp(-(t - 0.012) * 40) if t > 0.012 else 0)
        out.append(hp * env * 0.6)
    return out


def bass(freq, dur):
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        x = math.sin(2 * math.pi * freq * t) + 0.35 * math.sin(4 * math.pi * freq * t) + 0.15 * math.sin(6 * math.pi * freq * t)
        env = min(1.0, t / 0.01) * (0.55 + 0.45 * math.exp(-t * 3)) * min(1.0, (dur - t) / 0.05)
        out.append(x * env)
    return out


def pad(root, minor, dur):
    third = 3 if minor else 4
    notes = [root + 12, root + 12 + third, root + 19, root + 24]
    freqs = [midi_hz(m) for m in notes]
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        x = 0.0
        for k, f in enumerate(freqs):
            x += math.sin(2 * math.pi * f * t + k) + 0.3 * math.sin(2 * math.pi * f * 1.003 * t)
        env = min(1.0, t / 0.25) * min(1.0, (dur - t) / 0.3)
        out.append(x / len(freqs) * env)
    return out


# ---------------------------------------------------------------- song builder

def ts(t):
    m = int(t // 60)
    s = t - m * 60
    return "%02d:%05.2f" % (m, s)


def build(song, tmp):
    sid = song["id"]
    beat = 60.0 / song["bpm"]
    total = song["total_beats"] * beat
    tail = 0.8
    n = int((total + tail) * SR)
    vocal = [0.0] * n
    music = [0.0] * n
    rng = random.Random(7)

    # Beat: kick on every beat, hat on off-beats, clap on 2 and 4, bass + pad per bar.
    k, c = kick(), clap(rng)
    hats = [hat(rng) for _ in range(4)]
    for b in range(song["total_beats"]):
        t = b * beat
        add(music, t, k, 0.9)
        add(music, t + beat / 2, hats[b % 4], 0.35)
        if b % 4 in (1, 3):
            add(music, t, c, 0.45)
    bars = song["total_beats"] // 4
    for bar in range(bars):
        root = song["chords"][bar % len(song["chords"])]
        minor = song["minor_first"] and bar % len(song["chords"]) == 0 or (not song["minor_first"] and bar % len(song["chords"]) == 1)
        t = bar * 4 * beat
        bf = midi_hz(root - 24)
        for half in range(2):
            add(music, t + half * 2 * beat, bass(bf, 2 * beat * 0.95), 0.32)
        add(music, t, pad(root, minor, 4 * beat), 0.10)

    # Vocal: one say call per word, placed on the grid.
    lrc_lines = []
    words_report = []
    pos = song["first_beat"]
    for line in song["lines"]:
        tags = []
        line_start = None
        last_end = None
        for text, beats in line:
            if text != "-":
                start = pos * beat
                s = fit_word(text, beats * beat, song["rate"], tmp)
                add(vocal, start, s, 1.0)
                end = start + len(s) / SR
                if line_start is None:
                    line_start = start
                tags.append("<%s>%s" % (ts(start), text))
                last_end = end
                words_report.append((text, start, end))
            pos += beats
        lrc_lines.append("[%s]%s <%s>" % (ts(line_start), " ".join(tags), ts(last_end)))

    first_word = song["first_beat"] * beat
    take_start = song["take_start_beat"] * beat
    take_end = round(words_report[-1][2] + 0.6, 2)
    assert first_word - take_start >= 0 and take_start >= 3.0

    # Mix: vocal on top of the beat.
    vpeak = max(abs(x) for x in vocal) or 1.0
    vocal = [x / vpeak * 0.8 for x in vocal]
    mix = [m * 0.55 + v for m, v in zip(music, vocal)]

    mix_wav = os.path.join(tmp, sid + ".wav")
    voc_wav = os.path.join(tmp, sid + "-vocal.wav")
    write_wav_mono(mix_wav, mix)
    write_wav_mono(voc_wav, vocal)
    run([FFMPEG, "-y", "-loglevel", "error", "-i", mix_wav, "-c:a", "aac", "-b:a", "96k", "-ac", "1",
         os.path.join(OUT_DIR, sid + ".m4a")])
    run([FFMPEG, "-y", "-loglevel", "error", "-i", voc_wav, "-c:a", "aac", "-b:a", "48k", "-ac", "1",
         os.path.join(OUT_DIR, sid + "-vocal.m4a")])

    lrc = ["[ti:%s]" % song["title"], "[ar:%s]" % song["artist"], "[by:tools/make_demo_song.py]",
           "[length:%s]" % ts(total)] + lrc_lines
    with open(os.path.join(OUT_DIR, sid + ".lrc"), "w", encoding="utf-8") as f:
        f.write("\n".join(lrc) + "\n")

    manifest = {
        "id": sid,
        "title": song["title"],
        "artist": song["artist"],
        "audio": sid + ".m4a",
        "vocal": sid + "-vocal.m4a",
        "lrc": sid + ".lrc",
        "takeStart": round(take_start, 2),
        "takeEnd": take_end,
        "coverHex": song["coverHex"],
    }
    with open(os.path.join(OUT_DIR, "song-%s.json" % sid), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print("%s: %.2f s audio, take %.2f-%.2f s (%.1f s), %d words" %
          (sid, total + tail, take_start, take_end, take_end - take_start, len(words_report)))
    for text, a, b in words_report:
        print("   %6.2f-%6.2f  %s" % (a, b, text))


def main():
    if not shutil.which("say"):
        raise SystemExit("needs macOS `say`")
    if not os.path.exists(FFMPEG):
        raise SystemExit("needs ffmpeg at " + FFMPEG)
    os.makedirs(OUT_DIR, exist_ok=True)
    only = set(sys.argv[1:])
    with tempfile.TemporaryDirectory() as tmp:
        for song in SONGS:
            if not only or song["id"] in only:
                build(song, tmp)


if __name__ == "__main__":
    main()
