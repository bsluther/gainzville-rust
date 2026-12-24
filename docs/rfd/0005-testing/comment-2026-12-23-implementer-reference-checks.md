# RFD 0005 comment: implementer, reference checks

- Date: 2026-12-23
- Lens: which of the RFD's findings were confirmed by running and fixed, and what that changes for the simulation.
- Read: RFD 0005 at 1ab7541; `core/src/mutators.rs`; `client/client.rs`; `server/server.rs`; `gv-sql/error.rs`; `generation/`

## Verdict
One finding is confirmed and fixed, in the commit that adds this comment: `create_entry` skipping its parent checks when the parent doesn't exist. It was one of several cases of the same kind. The other findings are untouched.

## Concerns
- Re: Findings, "`create_entry` skips its parent checks … Not checked": checked. On SQLite the result was a database error (code 787) at commit and nothing stored, not a dangling parent. Foreign keys are deferred, so the write-site mapping to `Rejected` in `gv-sql/error.rs` never saw it.
- Probing found the same for an unknown owner (`create_entry`, `create_activity`, `create_attribute`), a missing source activity, and a template entry's owner or activity. All now return `Rejected(NotFound)` naming the missing id.
- Re: "It fails on a database error": that signal is sharper now. A foreign-key failure at commit is left as `Database` on purpose, so it means a mutator wrote inconsistent deltas, not that an action named something missing.
- Re: "rejection tests … assert only `is_err()`": the new test asserts the variant and that the message names the id. It fails on the old code.

## Missing
- Reach. The generators pick parents, owners and activities from the model and never set a source activity, so the simulation never tries a missing reference. It passed before and after.
- The new test is a table of examples in `client/tests/tests.rs`, not a simulation check.
- `require_actors` reads every actor id; there is no point lookup.

## Recommendation
Add a recipe that takes a valid action and breaks one reference. With it, the simulation would cover these seven cases and any later one, and the example test could go.

## Can expand on
- The probe and its results per action.
- Why commit-time failures were not reclassified instead.
