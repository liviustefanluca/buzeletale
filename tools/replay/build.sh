#!/bin/sh
# Builds the macOS replay harness from the app's own model and scoring code.
cd "$(dirname "$0")/../.." && mkdir -p tools/out && swiftc -O -o tools/out/replay \
  BuzeleTale/Core/Models.swift BuzeleTale/Scoring/LipSyncScorer.swift BuzeleTale/Scoring/ScoringSupport.swift \
  BuzeleTale/Scoring/VisemeScoring.swift BuzeleTale/Scoring/VocalLoudnessAnalyzer.swift tools/replay/main.swift
