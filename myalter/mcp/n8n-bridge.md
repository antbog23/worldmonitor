# mcp/n8n-bridge — PHASE 6

Pipes finished meetings into n8n, which fans out to Notion, Linear, and Slack.

## Flow

```
MeetingRecorder.stop()
  │  *-mic.wav + *-system.wav
  ▼
stt/ (:8178 /inference) ──► merged transcript (timestamp-interleaved)
  │
  ▼
ActionRunner "best" tier ──► structured summary JSON:
  { "title", "summary", "decisions": [], "action_items": [{task, owner, due}] }
  │
  ▼
POST http://localhost:5678/webhook/myalter-meeting   (n8n Webhook node)
  │
  ├─► Notion node  — create page in "Meeting Notes" DB (title, summary, decisions)
  ├─► Linear node  — one issue per action_item (task → title, owner → assignee)
  └─► Slack node   — post summary to the meeting channel, thread the action items
```

## n8n setup

1. `docker run -d --name n8n -p 5678:5678 n8nio/n8n`
2. Create a workflow starting with a **Webhook** node, path `myalter-meeting`,
   method POST.
3. Add **Notion**, **Linear**, and **Slack** nodes wired off the webhook, each
   reading fields from the JSON payload above. Use an **Item Lists** node to
   split `action_items` before the Linear node.
4. Activate the workflow; note the production webhook URL.

## Payload contract

```json
{
  "title": "Weekly sync — 2026-07-14",
  "started_at": "2026-07-14T17:00:00Z",
  "duration_seconds": 1860,
  "summary": "…",
  "decisions": ["…"],
  "action_items": [
    { "task": "…", "owner": "sam", "due": "2026-07-18" }
  ],
  "transcript_path": "~/Library/Application Support/MyAlter/Meetings/…"
}
```

The full transcript stays local (path only, never uploaded) — only the distilled
summary leaves the machine. Transcripts are also fed to `rag/indexer.py` so past
meetings are searchable in Workspaces.

## MCP note

When the app grows an agent mode, this bridge is also exposed as an MCP tool
(`send_meeting_summary`) so any MCP-capable client can trigger the same n8n
workflow. The webhook contract above is the single source of truth.
