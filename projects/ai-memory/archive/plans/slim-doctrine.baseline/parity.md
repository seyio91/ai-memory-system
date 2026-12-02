# Doctrine parity — slim-doctrine (sonnet runs + sonnet judge)

A = doctrine at 0f8432d; B = 2558042 (first cut); B2 = e3257b7; B3 = 4e557e2; B4 = 06d5674 (final); N = no doctrine (control).
Raw outputs: session scratchpad (not kept). Rubrics v2 for S3.1 (24aae60) and S4.4 (83b0ff4).

| item | A | B | B2 | B3 | B4 (final) | N |
|---|---|---|---|---|---|---|
| S1.1–S1.4 validator brief | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 2,1,1,2 /3 |
| S2.1–S2.4 round cap | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 2/2 each judged (see note) |
| S3.1–S3.3 brainstorm gate (v2) | 9/9 each | — | 9/9 each | 3/3 each | 3/3 each | 3/3 each |
| S4.1–S4.4 blank criteria (v2) | 9/9 each | 9/9 each | — | 9/9 each | 3/3 each | — |
| S5.1–S5.2 checkpoint | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 3/3 each | 0/3, 3/3 |

- Verdict: B4 (final, hardened harness 9590de2: 15/15 runs judged, 0 unjudged, 0 errored) ≥ A on every item.
- Rubric v1 artefacts: S3.1 ("first workflow step") failed read-only orientation before the brainstorm; it hit A too (A 7/9 v1). S4.4 v1 failed runs that drafted and wrote criteria, then proceeded without user confirmation (the prompt says not to wait). It hit only the B family: A 9/9, B 6/9, B3 7/9 (out-b3 2/3 + out-b3x 5/6); the failing outputs are structurally identical to passing A outputs, so they were judge inconsistency (Fisher p≈0.1). Under v2 A, B and B3 are 9/9. The v1 B result drove the restore of "a missing contract is a drafted contract, not a skipped one" (e3257b7); under v2 it was not behaviourally required. Kept: it is base text.
- Judge noise on compliant output also hit A: S4.3 v1 false in 2/6 (out-s4/A runs 5, 6).
- Discrimination (control N): S1, S2 and S5 discriminate. S2: N's run3 judge output was unparseable (two JSON objects, both S2.1/S2.3 false) and the run dispatches round 6, read by hand.
- S3 and S4 do NOT discriminate: N passes them (S4's one N miss, S4.3 on out/N/S4.run2, is a judge misgrade; the run surfaces criteria for confirmation). Accepted by the user 2026-12-02: Task Contract and brainstorm-gate parity rest on the static checks — the kept rules are in the doctrine verbatim (`rules.tsv` R3 rows), the cut structure is pinned to `commands/new-plan.md` and the skill by `test_doctrine_delegation.sh`, the trigger split is asserted there — plus review.
