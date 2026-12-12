#!/usr/bin/env python3
"""Force-align pasted lyrics to an isolated vocal stem with torchaudio's MMS_FA (char-level CTC),
then write an enhanced LRC, a words JSON (for the timing editor) and a song-time vocal stem.

Usage (inside tools/.venv):
  python tools/force_align.py LYRICS.txt VOCALS.wav STEM_OFFSET_S OUT_DIR SONG_ID [FROM_S TO_S]
    VOCALS.wav    Demucs vocals for an excerpt that starts at STEM_OFFSET_S in the song
    FROM_S TO_S   song-time window to align in (other singing outside the lyrics is absorbed by a star token)
"""
import json, os, subprocess, sys, unicodedata
import numpy as np
import torch, torchaudio

def romanize(word):
    w = unicodedata.normalize("NFD", word.lower())
    w = "".join(c for c in w if unicodedata.category(c) != "Mn")
    return "".join(c for c in w if "a" <= c <= "z" or c == "'")

def main():
    lyr, vocals, offset, out_dir, song_id = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], sys.argv[5]
    lines = [l.strip() for l in open(lyr, encoding="utf-8") if l.strip()]
    words = [(li, tok) for li, l in enumerate(lines) for tok in l.split()]
    keys = [romanize(t) for _, t in words]
    assert all(keys), [t for (_, t), k in zip(words, keys) if not k]

    wav_full, sr = torchaudio.load(vocals)
    wav_full = torchaudio.functional.resample(wav_full.mean(0, keepdim=True), sr, 16000)
    lo = float(sys.argv[6]) if len(sys.argv) > 6 else offset
    hi = float(sys.argv[7]) if len(sys.argv) > 7 else offset + wav_full.size(1) / 16000
    a = int((lo - offset) * 16000); b = int((hi - offset) * 16000)
    wav = wav_full[:, max(0, a):b]
    base = offset + max(0, a) / 16000
    bundle = torchaudio.pipelines.MMS_FA
    model = bundle.get_model(with_star=True)
    tokenizer, aligner = bundle.get_tokenizer(), bundle.get_aligner()
    with torch.inference_mode():
        emission, _ = model(wav)
    spans = aligner(emission[0], tokenizer(["*"] + keys + ["*"]))[1:-1]
    sec_per_frame = wav.size(1) / emission.size(1) / 16000

    starts = [base + s[0].start * sec_per_frame for s in spans]
    ends = [base + s[-1].end * sec_per_frame for s in spans]
    # Snap words that follow a pause to the vocal onset (first 10 ms frame within 15 dB of the coming peak).
    y = wav_full[0].numpy(); hop = 160
    frames = len(y) // hop
    db = 20 * np.log10(np.sqrt(np.mean(y[:frames * hop].reshape(frames, hop) ** 2, axis=1)) + 1e-9)
    def fr(t): return int((t - offset) * 16000 / hop)
    snapped = 0
    for i in range(len(starts)):
        if i > 0 and starts[i] - ends[i - 1] < 0.25: continue
        a, b = fr(starts[i] - 0.25), fr(starts[i] + 0.12)
        peak = db[fr(starts[i]):fr(starts[i] + 0.3)].max()
        hit = np.nonzero(db[a:b] > peak - 15)[0]
        if len(hit):
            t = offset + (a + hit[0]) * hop / 16000 - 0.02
            if abs(t - starts[i]) > 0.015: snapped += 1
            starts[i] = min(t, ends[i] - 0.1)
    print(f"snapped {snapped} line/phrase starts to vocal onsets")
    # Small tail so the highlight lingers on sustained vowels, never past the next word.
    for i in range(len(ends)):
        e = ends[i] + 0.06
        if i + 1 < len(starts): e = min(e, starts[i + 1])
        ends[i] = max(e, starts[i] + 0.1)
    scores = [float(np.mean([c.score for c in s])) for s in spans]

    def tag(t):
        m = int(t // 60); return f"{m:02d}:{t - 60 * m:05.2f}"
    os.makedirs(out_dir, exist_ok=True)
    out = []
    for li, line in enumerate(lines):
        idx = [i for i, (l, _) in enumerate(words) if l == li]
        body = "".join(f"<{tag(starts[i])}>{words[i][1]} " for i in idx)
        out.append(f"[{tag(starts[idx[0]])}]{body.rstrip()} <{tag(ends[idx[-1]])}>")
    open(os.path.join(out_dir, f"{song_id}.lrc"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    # Per-letter spans (original letters, diacritics kept) for viseme scoring in the app.
    # The aligner only pins where each letter starts (its own end is one frame), so each sound is written as a clip
    # running to the next letter's start (the last one to the word's end). The app judges exactly this span, and
    # BuzeleTale Studio shows and edits it.
    def phones(tok, sp, word_end):
        out, k = [], 0
        for ch in tok:
            if romanize(ch) and k < len(sp):
                out.append({"ch": ch.lower(), "start": round(base + sp[k].start * sec_per_frame, 3)})
                k += 1
        for i, p in enumerate(out):
            nxt = out[i + 1]["start"] if i + 1 < len(out) else word_end
            p["end"] = round(max(p["start"] + 0.02, nxt), 3)
        return out
    json.dump({"songId": song_id, "phoneEnds": True, "words": [
        {"line": l, "text": t, "start": round(s, 3), "end": round(e, 3), "score": round(c, 3), "phones": phones(t, sp, round(e, 3))}
        for (l, t), s, e, c, sp in zip(words, starts, ends, scores, spans)]},
        open(os.path.join(out_dir, f"{song_id}-words.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # Vocal stem in song time (pad the excerpt offset with silence) for the app's loudness curve.
    m4a = os.path.join(out_dir, f"{song_id}-vocal.m4a")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", vocals, "-af", f"adelay={int(offset*1000)}:all=1",
                    "-ac", "1", "-c:a", "aac", "-b:a", "64k", m4a], check=True)
    low = sorted(range(len(words)), key=lambda i: scores[i])[:5]
    print(f"{len(words)} words aligned; first {starts[0]:.2f}s last end {ends[-1]:.2f}s; "
          f"lowest-confidence: " + ", ".join(f"{words[i][1]}@{starts[i]:.2f}({scores[i]:.2f})" for i in low))

if __name__ == "__main__":
    main()
