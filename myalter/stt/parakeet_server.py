#!/usr/bin/env python3
"""PHASE 3 — Option B: Parakeet-MLX transcription server (Apple Silicon native).

Faster and more accurate than whisper base on M-series Macs; runs on the ANE/GPU
via MLX with no Docker overhead.

    pip install parakeet-mlx flask
    python parakeet_server.py            # listens on :8178, same port as whisper

API (whisper.cpp-compatible so the app doesn't care which backend runs):
    POST /inference   multipart form, field "file" = wav/mp3/m4a
    → {"text": "..."}
"""
from __future__ import annotations

import tempfile
from pathlib import Path

from flask import Flask, jsonify, request

MODEL_NAME = "mlx-community/parakeet-tdt-0.6b-v2"
PORT = 8178

app = Flask(__name__)
_model = None


def get_model():
    global _model
    if _model is None:
        from parakeet_mlx import from_pretrained

        print(f"Loading {MODEL_NAME} …")
        _model = from_pretrained(MODEL_NAME)
    return _model


@app.post("/inference")
def inference():
    if "file" not in request.files:
        return jsonify({"error": "multipart field 'file' required"}), 400

    upload = request.files["file"]
    suffix = Path(upload.filename or "audio.wav").suffix or ".wav"
    with tempfile.NamedTemporaryFile(suffix=suffix, delete=True) as tmp:
        upload.save(tmp.name)
        result = get_model().transcribe(tmp.name)

    return jsonify(
        {
            "text": result.text,
            "segments": [
                {"start": s.start, "end": s.end, "text": s.text}
                for s in getattr(result, "sentences", [])
            ],
        }
    )


@app.get("/health")
def health():
    return jsonify({"status": "ok", "model": MODEL_NAME})


if __name__ == "__main__":
    get_model()  # fail fast if the model can't load
    app.run(host="127.0.0.1", port=PORT)
