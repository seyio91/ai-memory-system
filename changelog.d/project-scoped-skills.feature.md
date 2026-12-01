- **A skill can now be scoped to projects in `skills.toml`.** A `[[skills]]` entry takes an
  optional `projects = ["a","b"]`; an entry without `url` is an authored skill from
  `skills/<name>` that declares scope only. `resolve-skills.sh` records the scope in
  `.skill-cache/skills.scope` and leaves `skills.lock` alone. `link-skills.sh` creates no
  global link for a scoped skill and removes a stale one it owns, and
  `sync-project-skills.sh` links it into each listed project's repo. `install.sh` and
  `sync-system.sh` run that sync after linking, and a failure there only warns.
  Dropping a project from `projects` removes that repo's link on the next sync, and
  `sync-system.sh` now runs a cached `resolve-skills.sh` on every sync (`--update` still
  re-fetches), so scope edits apply without `--update`.
