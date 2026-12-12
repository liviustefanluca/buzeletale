#!/usr/bin/env python3
"""Local waveform timing editor for one song.

  python3 tools/timing_editor/server.py SONG_DIR SONG_ID MIX_AUDIO VOCALS_AUDIO [START_S END_S]

Serves http://127.0.0.1:8765 : vocal + mix waveforms with draggable word marks.
"Salvează" writes SONG_DIR/<id>-words.json and SONG_DIR/<id>.lrc (then rebuild the app).
"""
import json, os, subprocess, sys, tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

song_dir, song_id, mix_src, voc_src = sys.argv[1:5]
win_start = float(sys.argv[5]) if len(sys.argv) > 5 else 20.0
win_end = float(sys.argv[6]) if len(sys.argv) > 6 else 78.0
here = os.path.dirname(os.path.abspath(__file__))
words_path = os.path.join(song_dir, f"{song_id}-words.json")
lrc_path = os.path.join(song_dir, f"{song_id}.lrc")
tmp = tempfile.mkdtemp(prefix="bt-editor-")

def excerpt(src, name):
    out = os.path.join(tmp, name)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(win_start), "-t", str(win_end - win_start),
                    "-i", src, "-ac", "1", "-ar", "22050", out], check=True)
    return out

audio = {"mix.wav": excerpt(mix_src, "mix.wav"), "vocals.wav": excerpt(voc_src, "vocals.wav")}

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
    def log_message(self, *a): pass
    def send(self, code, body, ctype):
        self.send_response(code); self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path in ("/", "/index.html"):
            self.send(200, open(os.path.join(here, "index.html"), "rb").read(), "text/html; charset=utf-8")
        elif self.path == "/data":
            d = json.load(open(words_path, encoding="utf-8"))
            d["windowStart"] = win_start
            self.send(200, json.dumps(d, ensure_ascii=False).encode(), "application/json")
        elif self.path.startswith("/audio/") and self.path[7:] in audio:
            self.send(200, open(audio[self.path[7:]], "rb").read(), "audio/wav")
        else:
            self.send(404, b"not found", "text/plain")
    def do_POST(self):
        if self.path != "/save": return self.send(404, b"", "text/plain")
        d = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        words = sorted(d["words"], key=lambda w: w["start"])
        json.dump({"songId": song_id, "words": words}, open(words_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        write_lrc(words)
        self.send(200, b'{"ok":true}', "application/json")

print("Timing editor: http://127.0.0.1:8765")
ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
