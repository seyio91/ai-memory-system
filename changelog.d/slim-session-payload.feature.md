- **The session payload is slimmer.** From `working.md`'s `## Checkpoints` it now injects only the
  latest entry's heading, its `**Resume:**` line and a pointer to the full entry in the file; older
  entries are no longer injected, so `AI_MEMORY_CHECKPOINT_WINDOW` no longer affects injection and its
  `docs/scripts.md` row is gone — remove any export of it from `config.local.sh`. The injected index drops the Triggers column from the Domain table
  (and from the markdown Domain Index table); `index.md` on disk and `regenerate-index.sh` are
  unchanged. Applies to every harness's payload.
