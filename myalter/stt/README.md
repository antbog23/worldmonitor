# stt/ — PHASE 3

Speech-to-text server on **:8178** with a whisper.cpp-compatible API, so the app
and meeting pipeline don't care which backend is running. Pick one:

## Option A — whisper.cpp (Docker, any Mac)

```bash
# One-time: download a model into the volume
docker compose run --rm whisper sh -c \
  "./models/download-ggml-model.sh base.en /models"

docker compose up -d
```

## Option B — Parakeet-MLX (native, Apple Silicon — faster & more accurate)

```bash
pip install parakeet-mlx flask
python parakeet_server.py
```

## Test either backend

```bash
curl http://localhost:8178/inference -F file=@sample.wav
# → {"text": "..."}
```

Meeting recordings from `MeetingRecorder.swift` land in
`~/Library/Application Support/MyAlter/Meetings/` as `*-mic.wav` / `*-system.wav`
pairs; feed both through `/inference` and merge by timestamp (Phase 6 pipeline).
