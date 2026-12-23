# Analysis implementation steps — started 2026-12-14

> **Purpose.** Records the plan agreed on 2026-12-14 for getting back into the analysis
> feature after a five-month break: build the query side bottom-up, one real use case at a
> time, instead of continuing to design ahead of any running code. It lists the use cases
> in the order we intend to build them and what each one forces into existence.
>
> **This is an ordering, not a design.** The design record is
> [handoff-2026-07-09.md](./handoff-2026-07-09.md) and `core/src/analysis/draft.rs`. Where
> running code and the draft disagree, the code is the newer evidence; the draft stays as
> the reference to pull types from as use cases need them.
>
> **Status lines are dated.** The "Status" column and §4 were true on 2026-12-23. The steps
> themselves are the durable part.

## 1. Approach

Agreed at the start, before any code:

- **Work toward real use cases.** Pick a use case, write its spec, evaluate it over data,
  and let that show which abstractions are needed. Start with the simplest.
- **Evaluate before typing.** Write a dynamically checked interpreter over cells first.
  Each runtime "wrong kind of cell" error marks a check that `resolve` (spec + catalog →
  types) will need later. The type layer starts as a payload-free tag (`TyKind`) and gains
  payloads only when a use case or the builder needs them.
- **Two UI loops, wired separately.**
  - *Output loop:* a hardcoded spec in Rust → eval → `ChartModel` over the FFI → an
    existing chart component, on live data.
  - *Input loop:* the query builder. It needs `resolve` as its legal-options oracle, so it
    starts after two or three use cases work.
- **Hand-built fixtures before generation.** The first use cases need known answers: a
  handful of entries you can count by hand. Random generation waits for the first
  property test or the need for volume in the UI.
- **`draft.rs` stays a reference.** New code lives in its own modules; types move out of
  the draft when a use case earns them. Whatever stays behind is visibly unearned.

## 2. The use-case ladder

Use cases come from [analysis-features.md](../analysis-features.md), ordered so each adds
roughly one new piece of machinery.

| # | Use case | New machinery | Chart | Status |
|---|---|---|---|---|
| 0 | Count of entries where activity == X | Expressions (slot reference, entry accessor, literal, `Eq`), tuples, filter, one aggregate, pipeline + segment | BigValue | done |
| 1 | Sets per day | Grouping; then time truncation, the per-spec time zone, entries with no instant | Bar / Line | grouping done, day key next (§3) |
| 2 | Sends by grade | Attribute accessor, a Select's options as part of its type, absent values, empty buckets | Bar | |
| 3 | Tonnage per week | Arithmetic, Mass typing, range folding, the aggregate typing table | Line | |
| 4 | Send rate | Per-aggregate filters, combining expression over several folds | BigValue / Line | |
| 5 | Climbs per session | `NearestAncestorWhere`, the forest, Entry-typed group keys | Bar | |
| 6 | Sessions with ≥ 10 climbs, per week | Two segments, `having` | Bar | |

Open questions from the handoff that the ladder runs into:

- **Case 1:** what truncating a timestamp returns (the handoff's Q4: a plain timestamp, or
  a bucket type carrying its grain), and which instant an entry contributes.
- **Case 2:** how a closed domain is carried on a type (Q5), and absence semantics for
  attribute access.
- **Case 4:** the draft's aggregate shape, fold bindings plus a combining expression. The
  code uses a simpler one-function aggregate until this case needs the split.

## 3. Case 1 in two steps

Case 1 adds two unrelated things, so they are built separately. A failure in time handling
can then not be confused with a failure in grouping.

1. **Count by activity.** Group by an accessor that already exists, count each group,
   output one tuple per group with a key slot and a count slot. Forces the segment
   structure, an `Int` cell, and the rule that an absent group key drops the row.
2. **Swap the key for the day.** Adds the instant accessor, a `Timestamp` cell, the time
   zone, and day truncation.

## 4. Order of the surrounding work

1. Case 0 in core.
2. Case 1 in core. Decided once case 0 worked, in preference to wiring the UI at case 0: a
   single count would mostly exercise FFI plumbing, while a grouped result has columns,
   which is what a chart consumes.
3. Output loop: wire a case 1 result to a bar chart in the Analysis tab.
4. Input loop: the builder, after two or three use cases.

Recorded as an idea, not decided: hold the builder's state in Rust (a partial spec plus
`resolve`) and expose a flat description to Swift, with Swift sending intents. It would
keep the recursive expression tree off the FFI, which uniffi 0.31 cannot carry as a typed
enum. It goes past where RFD 3 currently stops ("UI state stays in Swift").

### Status, 2026-12-23

- Case 0 is done, as the test `count_entries_of_activity`
  (`SELECT count(*) FROM entries WHERE activity = <activity>`).
- Case 1 step one is done, as the test `count_entries_by_activity`
  (`SELECT activity, count(*) FROM entries GROUP BY activity`).
- Next: case 1 step two, the day key.

Both tests are in `core/src/analysis/segment.rs`. They double as the list of supported use
cases: one test per use case, each building a pipeline and asserting on its result.
