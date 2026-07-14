# router/ — PHASE 2

LiteLLM proxy exposing three tier aliases the app calls by name:

| Alias | Purpose | Cloud model | Local fallback (Ollama) |
|-------|---------|-------------|--------------------------|
| `light` | trivial rewrites, short answers | Claude Haiku 4.5 | `llama3.2:3b` |
| `fast`  | everyday tasks | Claude Sonnet 5 | `qwen2.5:14b` |
| `best`  | long context, reasoning, **vision** | Claude Opus 4.8 | `llama3.2-vision:11b` |

## Run

```bash
# Local models (optional but recommended — run natively for GPU access):
brew install ollama && ollama serve &
ollama pull llama3.2:3b qwen2.5:14b llama3.2-vision:11b

# Router:
export ANTHROPIC_API_KEY=sk-ant-...
docker compose up -d

# Smoke test:
curl http://localhost:4000/v1/chat/completions \
  -H "Authorization: Bearer sk-myalter" -H "Content-Type: application/json" \
  -d '{"model":"light","messages":[{"role":"user","content":"ping"}]}'
```

The app reads `MYALTER_ROUTER_URL` (default `http://localhost:4000/v1/chat/completions`)
and `MYALTER_ROUTER_KEY` (default `sk-myalter`, matching `master_key` in
`litellm-config.yaml`).
