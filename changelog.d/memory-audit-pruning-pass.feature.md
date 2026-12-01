- **`/lint-memory --audit` now finds cost as well as errors, and can apply the result.** The
  auditor adds Duplicate and Condense verdicts, requires a reason on every Keep, and gets the
  always-loaded files as inputs. A cold second pass re-judges the Keep rows without the first
  pass's evidence and is appended to the report as `## Second pass`. A new apply step edits
  `memory.md` for the rows you pick, after a backup to `audits/memory-<date>.bak.md`; lines
  carrying more than one row are only rewritten on confirmation.
