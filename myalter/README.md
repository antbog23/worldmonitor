# MyAlter

A local-first macOS AI copilot: a menu-bar app summoned with **⌥Space** that reads
your current app context (Accessibility tree or screenshot), routes prompts through
a local LiteLLM router (with Ollama fallback), and can auto-insert results back
into whatever app you were using. Later phases add speech-to-text, a JSON action
library, meeting recording, n8n automation, and local RAG workspaces.

## Roadmap — Phase Table

| Phase | Directory | Deliverable | Status |
|-------|-----------|-------------|--------|
| 1 | `app/` | Swift menu-bar shell: ⌥Space hotkey, floating prompt panel, AX context, screenshot fallback, auto-insert | ✅ Scaffolded |
| 2 | `router/` | LiteLLM proxy with `light` / `fast` / `best` tiers + Ollama local fallback | ✅ Scaffolded |
| 3 | `stt/` | Speech-to-text: whisper.cpp Docker server **or** Parakeet-MLX native server | ✅ Scaffolded |
| 4 | `actions/` | JSON action library + JSON Schema (prompt templates, tiers, insert behavior) | ✅ Scaffolded |
| 5 | `app/Sources/MyAlter/Audio/` | Meeting recorder: system-audio tap + mic + meeting auto-detect | ✅ Scaffolded |
| 6 | `mcp/`, `rag/` | n8n bridge (meeting → Notion/Linear/Slack) + Workspaces local RAG (sqlite-vec) | ✅ Scaffolded |

## Data Flow

### Prompt flow (Phase 1–2)

```
⌥Space
  │
  ▼
┌─────────────────┐   AX tree walk    ┌──────────────────┐
│  Prompt Panel    │◄─────────────────│ Appsense.swift    │  window text + selection
│  (MyAlterApp)    │                  └──────────────────┘
│                  │   AX empty/denied ┌──────────────────┐
│                  │◄─────────────────│ ScreenVision.swift│  SCK screenshot → vision model
└────────┬────────┘                  └──────────────────┘
         │ prompt + context
         ▼
┌──────────────────┐   tier: light/fast/best   ┌──────────────┐
│ ActionRunner     │──────────────────────────►│ LiteLLM :4000 │──► cloud models
│  .swift          │   vision path if image    │  (router/)    │──► Ollama (local)
└────────┬────────┘                            └──────────────┘
         │ result
         ▼
┌──────────────────┐
│ AutoInsert.swift  │  clipboard swap + synthesized ⌘V, restores clipboard
└──────────────────┘
```

### Meeting flow (Phase 5–6)

```
Zoom/Meet/Teams detected
  │
  ▼
MeetingRecorder.swift ──► system-audio tap + mic ──► stt/ (whisper.cpp or Parakeet)
                                                        │ transcript
                                                        ▼
                                              mcp/n8n-bridge (webhook)
                                                        │
                                        ┌───────────────┼───────────────┐
                                        ▼               ▼               ▼
                                      Notion          Linear          Slack

rag/indexer.py ◄── transcripts + files ──► sqlite-vec "Workspaces" for local retrieval
```

## Layout

```
myalter/
├── README.md                          # this file
├── CLAUDE.md                          # build log / agent notes
├── app/                               # PHASE 1 — Swift menu-bar shell
│   ├── Package.swift
│   └── Sources/MyAlter/
│       ├── MyAlterApp.swift           # ⌥Space hotkey, floating prompt panel
│       ├── Context/Appsense.swift     # AX tree walk: window text + selection
│       ├── Context/ScreenVision.swift # SCK screenshot fallback → vision model
│       ├── Insert/AutoInsert.swift    # clipboard + synthesized ⌘V, restores clipboard
│       ├── Actions/ActionRunner.swift # calls LiteLLM, picks tier, vision path
│       └── Audio/MeetingRecorder.swift# system-audio tap + mic + auto-detect (PHASE 5)
├── router/                            # PHASE 2 — LiteLLM (light/fast/best) + Ollama
├── stt/                               # PHASE 3 — whisper.cpp Docker OR Parakeet-MLX server
├── actions/                           # PHASE 4 — JSON action library + schema
├── mcp/n8n-bridge.md                  # PHASE 6 — meeting → n8n → Notion/Linear/Slack
├── rag/indexer.py                     # PHASE 6 — Workspaces (sqlite-vec local RAG)
└── scripts/permissions-check.sh
```

## Getting started

```bash
# 1. Check macOS permissions (Accessibility, Screen Recording, Microphone)
./scripts/permissions-check.sh

# 2. Start the model router (needs OPENAI_API_KEY / ANTHROPIC_API_KEY or a running Ollama)
cd router && docker compose up -d

# 3. Build & run the menu-bar app (macOS 14+, Xcode toolchain)
cd app && swift run

# 4. Optional: speech-to-text server
cd stt && docker compose up -d          # whisper.cpp
#   or: pip install parakeet-mlx && python stt/parakeet_server.py   # Apple Silicon

# 5. Optional: local RAG workspaces
pip install sqlite-vec openai && python rag/indexer.py index ~/Documents/notes --workspace notes
```
