#!/usr/bin/env python3
"""BuzeleTale Studio: local word-timing console for one song.

  python3 tools/timing_editor/server.py SONG_DIR SONG_ID MIX VOCALS [START END]
          [--instrumental PATH --instrumental-offset SECONDS] [--port 8765]

Serves http://127.0.0.1:8765 with the mix, the isolated voice and (optionally) the instrumental,
the aligned words and letters, and the song info from SONG_DIR/song-<id>.json.
"Salvează" writes SONG_DIR/<id>-words.json and SONG_DIR/<id>.lrc (then rebuild the app).
"""
import argparse, json, os, shutil, subprocess, tempfile, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ap = argparse.ArgumentParser()
ap.add_argument("song_dir"); ap.add_argument("song_id"); ap.add_argument("mix"); ap.add_argument("vocals")
ap.add_argument("start", nargs="?", type=float, default=20.0)
ap.add_argument("end", nargs="?", type=float, default=78.0)
ap.add_argument("--instrumental"); ap.add_argument("--instrumental-offset", type=float, default=0.0)
ap.add_argument("--port", type=int, default=8765)
a = ap.parse_args()

here = os.path.dirname(os.path.abspath(__file__))
words_path = os.path.join(a.song_dir, f"{a.song_id}-words.json")
lrc_path = os.path.join(a.song_dir, f"{a.song_id}.lrc")
manifest_path = os.path.join(a.song_dir, f"song-{a.song_id}.json")
tmp = tempfile.mkdtemp(prefix="bt-studio-")
# Every save keeps the previous file in tools/out/studio-backups (git-ignored); the first one keeps the aligner's version.
bak_dir = os.path.join(here, "..", "out", "studio-backups"); os.makedirs(bak_dir, exist_ok=True)
first = os.path.join(bak_dir, f"{a.song_id}-words-original.json")
if os.path.exists(words_path) and not os.path.exists(first): shutil.copy(words_path, first)

def excerpt(src, name, src_offset=0.0):
    """Mono 22.05 kHz WAV of song time [start, end]; `src_offset` = song time where `src` begins."""
    out = os.path.join(tmp, name)
    ss = max(0.0, a.start - src_offset)
    pad = max(0.0, src_offset - a.start)
    af = f"adelay={int(pad * 1000)}:all=1" if pad > 0 else "anull"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(ss), "-i", src, "-t", str(a.end - a.start),
                    "-af", af, "-ac", "1", "-ar", "22050", out], check=True)
    return out

audio = {"mix.wav": excerpt(a.mix, "mix.wav"), "vocals.wav": excerpt(a.vocals, "vocals.wav")}
if a.instrumental:
    audio["instrumental.wav"] = excerpt(a.instrumental, "instrumental.wav", a.instrumental_offset)

def tag(t):
    m = int(t // 60); return f"{m:02d}:{t - 60 * m:05.2f}"

def write_lrc(words):
    lines = {}
    for w in words: lines.setdefault(w["line"], []).append(w)
    out = []
    for li in sorted(lines):
        ws = sorted(lines[li], key=lambda w: w["start"])
        body = "".join(f"<{tag(w['start'])}>{w['text']} " for w in ws)
        out.append(f"[{tag(ws[0]['start'])}]{body.rstrip()} <{tag(ws[-1]['end'])}>")
    open(lrc_path, "w", encoding="utf-8").write("\n".join(out) + "\n")

class H(BaseHTTPRequestHandler):
    def log_message(self, *x): pass
    def send(self, code, body, ctype):
        self.send_response(code); self.send_header("Content-Type", ctype)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path in ("/", "/index.html"):
            self.send(200, open(os.path.join(here, "index.html"), "rb").read(), "text/html; charset=utf-8")
        elif self.path == "/data":
            d = json.load(open(words_path, encoding="utf-8"))
            m = json.load(open(manifest_path, encoding="utf-8")) if os.path.exists(manifest_path) else {}
            d.update({"windowStart": a.start, "windowEnd": a.end, "title": m.get("title", a.song_id),
                      "artist": m.get("artist", ""), "takeStart": m.get("takeStart"), "takeEnd": m.get("takeEnd"),
                      "stems": [k[:-4] for k in audio]})
            self.send(200, json.dumps(d, ensure_ascii=False).encode(), "application/json")
        elif self.path.startswith("/audio/") and self.path[7:] in audio:
            self.send(200, open(audio[self.path[7:]], "rb").read(), "audio/wav")
        else:
            self.send(404, b"not found", "text/plain")
    def do_POST(self):
        if self.path != "/save": return self.send(404, b"", "text/plain")
        d = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        words = sorted(d["words"], key=lambda w: w["start"])
        if os.path.exists(words_path):
            shutil.copy(words_path, os.path.join(bak_dir, f"{a.song_id}-words-{time.strftime('%Y%m%d-%H%M%S')}.json"))
        json.dump({"songId": a.song_id, "phoneEnds": True, "words": words}, open(words_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        write_lrc(words)
        self.send(200, b'{"ok":true}', "application/json")

print(f"BuzeleTale Studio: http://127.0.0.1:{a.port}", flush=True)
ThreadingHTTPServer(("127.0.0.1", a.port), H).serve_forever()
