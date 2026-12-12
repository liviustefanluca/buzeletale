#!/usr/bin/env python3
"""Align user-supplied lyrics to whisper.cpp word timestamps and write an enhanced LRC
plus a "vocal activity" audio file the app uses for its loudness curve (no stem needed).

Usage:
  python3 tools/align_lyrics.py LYRICS.txt WHISPER.json OFFSET_S OUT_DIR SONG_ID
    LYRICS.txt   one sung line per line
    WHISPER.json whisper-cli -ml 1 -sow -oj output for an excerpt
    OFFSET_S     song time where the excerpt starts
"""
import difflib, json, math, os, struct, subprocess, sys, unicodedata, wave

def norm_char(c):
    c = unicodedata.normalize("NFD", c.lower())
    c = "".join(x for x in c if unicodedata.category(x) != "Mn")
    return c if c.isalnum() else ""

def main():
    lyr_path, wj_path, offset, out_dir, song_id = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], sys.argv[5]
    lines = [l.strip() for l in open(lyr_path, encoding="utf-8") if l.strip()]
    segs = [s for s in json.load(open(wj_path))["transcription"] if s["text"].strip()]

    # Whisper side: one entry per normalized character, with an interpolated time.
    w_chars, w_times = [], []
    for s in segs:
        a = offset + s["offsets"]["from"] / 1000
        b = offset + s["offsets"]["to"] / 1000
        cs = [norm_char(c) for c in s["text"]]
        cs = [c for c in cs if c]
        for i, c in enumerate(cs):
            w_chars.append(c)
            w_times.append(a + (b - a) * i / max(1, len(cs)))
        if cs:
            w_chars.append("|"); w_times.append(b)

    # Lyrics side.
    words = []  # (line_idx, display_text, [char positions in l_chars])
    l_chars = []
    for li, line in enumerate(lines):
        for tok in line.split():
            pos = []
            for c in tok:
                n = norm_char(c)
                if n:
                    pos.append(len(l_chars)); l_chars.append(n)
            l_chars.append("|")
            words.append([li, tok, pos])

    sm = difflib.SequenceMatcher(None, l_chars, w_chars, autojunk=False)
    lmap = {}
    for a, b, size in sm.get_matching_blocks():
        for k in range(size):
            lmap[a + k] = w_times[b + k]

    starts = []
    for w in words:
        ts = [lmap[p] for p in w[2] if p in lmap]
        starts.append(min(ts) if ts else None)
    # Fill gaps by linear interpolation.
    known = [i for i, t in enumerate(starts) if t is not None]
    for i, t in enumerate(starts):
        if t is None:
            prev = max([k for k in known if k < i], default=None)
            nxt = min([k for k in known if k > i], default=None)
            if prev is not None and nxt is not None:
                starts[i] = starts[prev] + (starts[nxt] - starts[prev]) * (i - prev) / (nxt - prev)
            elif prev is not None:
                starts[i] = starts[prev] + 0.4 * (i - prev)
            else:
                starts[i] = starts[nxt] - 0.4 * (nxt - i)
    ends = []
    for i, w in enumerate(words):
        ts = [lmap[p] for p in w[2] if p in lmap]
        own_end = (max(ts) + 0.25) if ts else starts[i] + 0.4
        nxt = starts[i + 1] if i + 1 < len(words) else None
        e = min(own_end, nxt) if nxt is not None and words[i + 1][0] == w[0] else own_end
        if nxt is not None: e = min(e, nxt)
        ends.append(max(e, starts[i] + 0.12))

    def tag(t):
        m = int(t // 60); s = t - 60 * m
        return f"{m:02d}:{s:05.2f}"

    os.makedirs(out_dir, exist_ok=True)
    lrc = []
    for li, line in enumerate(lines):
        idx = [i for i, w in enumerate(words) if w[0] == li]
        parts = "".join(f"<{tag(starts[i])}>{words[i][1]} " for i in idx)
        lrc.append(f"[{tag(starts[idx[0]])}]{parts.rstrip()} <{tag(ends[idx[-1]])}>")
    with open(os.path.join(out_dir, f"{song_id}.lrc"), "w", encoding="utf-8") as f:
        f.write("\n".join(lrc) + "\n")

    # Vocal-activity proxy: noise bursts during words (amplitude ramps 40 ms), silence elsewhere.
    sr = 8000
    dur = ends[-1] + 5
    n = int(dur * sr)
    env = [0.0] * n
    for s, e in zip(starts, ends):
        a, b = int(s * sr), int(e * sr)
        ramp = int(0.04 * sr)
        for k in range(a, min(b, n)):
            g = min(1.0, (k - a) / ramp, (b - k) / ramp)
            env[k] = max(env[k], 0.8 * g)
    import random
    random.seed(1)
    wav_path = os.path.join(out_dir, f"{song_id}-vocal.wav")
    with wave.open(wav_path, "wb") as wf:
        wf.setnchannels(1); wf.setsampwidth(2); wf.setframerate(sr)
        wf.writeframes(b"".join(struct.pack("<h", int(32767 * env[k] * random.uniform(-1, 1))) for k in range(n)))
    m4a = os.path.join(out_dir, f"{song_id}-vocal.m4a")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", wav_path, "-c:a", "aac", "-b:a", "32k", m4a], check=True)
    os.remove(wav_path)
    print(f"{len(words)} words, {len(lines)} lines, first {starts[0]:.2f}s, last end {ends[-1]:.2f}s, "
          f"{sum(1 for w in words if any(p in lmap for p in w[2]))} matched")

if __name__ == "__main__":
    main()
