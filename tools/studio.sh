#!/bin/sh
# Opens BuzeleTale Studio for Valuri Mari (licensed files stay in git-ignored folders).
cd "$(dirname "$0")/.."
L=BuzeleTale/Resources/Songs/Licensed
exec python3 tools/timing_editor/server.py "$L" valuri-mari licensed/valuri-mari.mp3 "$L/valuri-mari-vocal.m4a" 31 73 \
  --instrumental tools/out/sep/htdemucs/vm-18-78/no_vocals.wav --instrumental-offset 18
