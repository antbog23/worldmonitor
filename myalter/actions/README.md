# actions/ — PHASE 4

JSON action library: reusable prompt templates the app surfaces as quick actions
in the ⌥Space panel.

- `action.schema.json` — JSON Schema (draft 2020-12) every action must satisfy.
- `actions.json` — the shipped library.

## Template placeholders

| Placeholder | Filled with |
|-------------|-------------|
| `{selection}` | `AppContext.selectedText` from Appsense |
| `{context}` | `AppContext.visibleText` (window text) |
| `{input}` | Text the user types into the panel |

## Fields

`tier` picks the router alias (`light`/`fast`/`best`); vision contexts always
escalate to `best`. `insert` controls the AutoInsert behavior:
`replace-selection`, `append`, `clipboard`, or `show-only`.

## Validate

```bash
pip install jsonschema
python3 - <<'PY'
import json, jsonschema
schema = json.load(open("action.schema.json"))
for a in json.load(open("actions.json"))["actions"]:
    jsonschema.validate(a, schema)
print("all actions valid")
PY
```
