# RFD 0006: Time zones on entries

- State: ideation
- Linear: none yet

## Question

Should an entry record the time zone it was logged in, next to its UTC time? If so: what
exactly is stored, when does capturing it start, and what reads it?

This came out of the analysis work on 2026-12-25 (grouping entries by day, see the
[analysis roadmap](../../analysis/roadmap-2026-12-25.md)), but it is a question about the
domain model, not about analysis. It is captured here so it isn't lost in an analysis working
plan.

Related: [RFD 2](../0002-dogfooding/0002-dogfooding.md) (why uncaptured information is the
expensive kind), [RFD 4](../0004-actions/0004-actions.md) (move and time edits are being
reshaped), [domain model](../../model.md) (canonical instant and day membership).

## Where things stand (2026-12-25)

- **Entries store UTC only.** Start and end are `DateTime<Utc>` inside the `Temporal` enum
  (`core/src/models/entry.rs`). SQLite stores them as text; Postgres as `TIMESTAMPTZ`, which
  keeps an instant and not a zone. Nothing records where the user was.
- **"Which day" is decided by the device, in Swift.** `LogDayStore.swift` computes a day as
  local midnight to the next local midnight with `Calendar.current`, and passes the bounds to
  Rust as UTC instants. So the day an entry appears under depends on the zone the device is in
  when you look, not the zone you were in when you logged it.
- **The model doc doesn't say whose midnight.** [model.md](../../model.md) says an entry that
  spans midnight "belongs to the day it started on", without naming a zone.
- **One place in core assumes 24-hour days.** `Forest::suggested_root_day_insertion_time`
  takes `day_start` and computes the day's end as `+ 24h` and noon as `+ 12h`, which is off
  by an hour on the two days a year the clocks change.
- **No zone handling exists in the workspace.** `chrono` is a dependency; `chrono-tz` is not.
  The unmerged `llm-import` branch does use `chrono-tz`: its importer takes "the IANA timezone
  the log's wall-clock times are anchored in" as an argument, converts to UTC, and does not
  keep the zone on the entry.

## Why store it

1. **Days that don't move.** An evening session logged in Denver is the next day in UTC.
   Grouping by local day needs a zone, and if that zone is "wherever the device is now", a
   year of history shifts when you travel or move. With a zone on the entry, each session
   stays on the day you experienced it.
2. **Showing the time you logged.** A 7 pm session should read as 7 pm when you look at it
   from another zone. This is the calendar problem: an appointment at home, viewed while
   travelling, shows a time you didn't expect, because the app renders it in the device's
   zone.
3. **It can't be recovered later.** RFD 2: "Information that was never recorded is not
   recoverable", and "Schema changes are cheapest before sync". A zone that wasn't captured
   while dogfooding is gone; the best a later backfill can do is assume one zone for
   everything.

## Lean (2026-12-25)

Store the zone as a name (an IANA identifier such as `America/Denver`) alongside the UTC
time. The UTC time stays the source of truth for *when*; the zone says what the local clock
read there.

- **A name, not a UTC offset.** An offset is enough to reconstruct the local time of a past
  moment, but a name also stays right for a planned entry in the future, where the offset
  depends on daylight-saving rules.
- **Entries without a zone need a fallback.** Everything logged so far has none. Whatever
  reads the zone has to accept a default: the device's zone, or a zone chosen by the user.
  Analysis is being built with that default as an explicit input for this reason.

Nothing here is decided. It is a lean from one conversation.

## What it would touch

- The `Entry` model, and with it both schemas (a new column on each; `TIMESTAMPTZ` does not
  carry it), the row and column mappings in `gv-sql`, and the FFI types.
- Swift supplying the zone when an entry is created or its time is edited.
- Sync, once it exists: the zone is one more field that has to merge.
- Generation and the simulation tests, which build entries.
- LLM import, which already knows the zone of the log it is reading and currently drops it.

## Open

- **Capture before use?** Following RFD 2's argument, storing the zone could come well before
  anything reads it. This is an inference from RFD 2, not something it says.
- **Where the field lives.** Inside `Temporal`, or beside it on `Entry`. Related: whether
  start and end can have different zones (a flight), and whether a set member, which carries
  only a duration, takes its zone from the sequence the way it takes its time.
- **Does the log's day view change?** Today it selects by the device's local day. If entries
  display at their own local time, an entry logged at 11 pm elsewhere could sit under a day
  that doesn't match the time shown on it. Either the day view also goes by the entry's zone,
  or the mismatch is accepted.
- **Does editing change the zone?** `MoveEntry` carries a `Temporal`, and RFD 4 is reshaping
  move and time edits. Moving an old entry to another day while travelling should probably
  not restamp it with the current zone.
- **Which zone a chart uses.** Likely the user's choice per chart: a dashboard figure wants
  the current zone, a training-block analysis should not shift. A zone does two jobs there,
  putting entries into days and deciding where "this week" starts, and they need not share a
  zone. Tracked in the [analysis roadmap](../../analysis/roadmap-2026-12-25.md).
- **Neighbouring ideas on the same type.** [consider.md](../../consider.md) asks whether root
  entries could carry just a date. The `llm-import` branch's `docs/domain-model-strain.md`
  proposes a precision marker (day or time) for entries with no definite time. Both would
  change `Temporal` too and are worth deciding together.

## Earlier positions this would change

- The older analysis design ([analysis-design-2.md](../../analysis-design-2.md), decision D3)
  bucketed by "an explicit timezone captured in the query", listed "no new synced tz data" as
  a benefit, and deferred "Travel/DST tz history & per-entry offsets". That file is part of
  the superseded research record, so it isn't binding, but this lean reverses that rationale.
- The [analysis handoff](../../analysis/handoff-2026-07-09.md) puts the zone on the saved
  spec ("timezone + week-start live per-spec"). That can coexist with a zone on entries:
  relative windows and date literals still need a zone that belongs to the query.
