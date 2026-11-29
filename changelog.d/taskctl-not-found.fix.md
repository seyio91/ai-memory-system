- **`taskctl get` of a missing task ref is its own error.** Exit code 4 with `{"error": ...,
  "code": "not_found"}` instead of the generic exit-1 error, so callers can distinguish a dead
  ref from a transient or config failure. Scoped to `get`: a Notion 404 `object_not_found` on
  any other verb is a config error (wrong or unshared `NOTION_DATA_SOURCE_ID`) and keeps the
  generic exit-1 error. The local provider raises `TaskNotFound` for an unknown ref; Notion's
  `get` maps only HTTP 404 `object_not_found` — 401/429/5xx and network failures keep the
  generic error.
