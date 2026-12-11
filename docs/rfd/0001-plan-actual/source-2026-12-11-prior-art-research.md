# Source: prior-art research on plan vs. actual (2026-12-11)

Two research-agent reports, commissioned before removing the plan/actual split from attribute
values. The question put to both: where do established systems put the plan/actual distinction
(per-field pair on one record, two linked records, template copied into a log, separate plan
structure), and does anyone give a strong argument for a per-field pair?

Reports are kept as delivered, lightly trimmed.

**Sourcing caveats.** Several hosts were blocked in the research session (hl7.org,
developer.garmin.com, martinfowler.com, oreilly.com, support.microsoft.com, rfc-editor.org), so
those findings come from search-result extracts or memory, not full pages. Each report marks what
was verified.

## Report 1: fitness software and clinical standards

Evidence key: **V** = source fetched; **S** = search-result snippets only; **M** = memory or
inference.

**Bottom line:** nobody found models plan/actual only as a per-field pair; every system with
planning has a separate plan structure of a different type from the log. But three fitness systems
(TrainingPeaks, wger, Liftosaur) also keep target fields beside actual fields on the executed
record, so per-field pairing is real prior art, as a frozen snapshot of the plan.

### Where the split lives

| System | Where plan/actual lives | Link | Independent? Can diverge? | Ev. |
|---|---|---|---|---|
| TrainingPeaks | One workout record with flat sibling fields: `TotalTime`/`TotalTimePlanned`, `Distance`/`DistancePlanned`, `TssActual`/`TssPlanned`, `IF`/`IFPlanned`, plus calories, energy, elevation gain, velocity, start time; a `Completed` bool. Interval plan is a separate `Structure` JSON blob. | Same record | Plan-only and actual-only (unplanned) both exist. One `WorkoutType` per record, so "planned run, did bike" can't sit on one record (M). | V |
| wger | Separate plan tree (Routine → Day → Slot → SlotEntry + per-field config rows). `WorkoutLog` also carries `repetitions`/`repetitions_target`, `weight`/`weight_target`, `rir`/`rir_target`, `rest`/`rest_target`. | Nullable FKs `routine`, `slot_entry` (`SET_NULL`) | Yes both ways; the log has its own required `exercise` FK; sessions can have no routine. | V |
| Liftosaur | Separate program (sets are expressions: `repsExpr`, `weightExpr`). Logged `ISet` pairs `reps`, `weight`, `rpe`, `minReps`, `originalWeight` with `completedReps`, `completedWeight`, `completedRpe`. | `programId`; optional `programExerciseId`, `programSetIndex` | Yes; every set field is optional. | V |
| Garmin FIT | Workout file (`workout_step` with target type and low/high range) vs. activity file (`lap`, `set`, `record`). | Optional `wkt_step_index` on `lap`, `set`, `segment_lap` | Fully independent; diverge freely. | V (SDK profile) |
| Apple | WorkoutKit `WorkoutPlan`/`CustomWorkout` vs. HealthKit `HKWorkout`. | `HKWorkout.workoutPlan: WorkoutPlan?` | Independent. | V (link); M (rest) |
| FHIR | Definition / Request / Event are different resource types. | Event `basedOn` → Request | Either exists alone; each has its own status. | S |
| openEHR | `INSTRUCTION` vs. `ACTION` entries. | `ACTION.instruction_details` (0..1) | Action can exist without an instruction. | S |
| intervals.icu | Calendar events (planned) vs. activities. | `paired_event_id` on the activity, auto-paired | Independent. | S |
| Hevy | Routine (sets allow `rep_range`) vs. workout (actual-only sets). | `routine_id` on the workout | Independent. | S (third-party docs) |
| Zwift `.zwo` | Plan-only file; the actual is a separate activity. | None | n/a | S/M |
| Strava | Actual only; no planned concept found in the API. | n/a | n/a | S |

Strong, Fitbod, Boostcamp and TrainHeroic: no public schema found, not researched.

### Dominant pattern

- **Health standards and device formats** (FHIR, openEHR, FIT, WorkoutKit, `.zwo`): separate
  records, optionally linked by reference.
- **Coaching and strength apps**: a template or program, plus a log that copies the targets in.
  Where pairs exist they cover a fixed, small set of comparable metrics with nullable targets.
  TrainingPeaks has no planned heart rate, power or cadence.
- **A generic `{plan, actual}` on every attribute value** has no precedent in what was looked at.

### Arguments

**Best for per-field pairing: snapshot plus no alignment problem.**

- Plans are mutable (routines get edited, progressions recompute), so the log must freeze what the
  target was. Sibling fields on the logged row are the cheapest way to do that. wger's `SET_NULL`
  links mean targets survive deletion of the routine.
- Comparison needs no join or matching. intervals.icu shows the cost of the alternative: it pairs
  heuristically (same day, same type, load within ±50%), and its forum has threads about
  activities that never pair.
- TrainingPeaks' compliance colours come straight from the pairs: green within ±20%, yellow
  50–79% or 121–150%, orange beyond, red not done, grey unplanned.

**Best against:**

- **Targets aren't the same type as actuals.** FIT targets are low/high ranges, Hevy has
  `rep_range`, Liftosaur has `minReps`, AMRAP flags and percentage `originalWeight`, wger has
  `max*` configs. A symmetric `{plan: T, actual: T}` is the wrong shape even in the systems that
  pair.
- **Divergence is structural, not per-field.** Extra sets, swapped exercises and unplanned
  sessions all need record-level independence, which every system above provides.
- **FHIR moved away from inline plans.** R5 removed the inline `CarePlan.activity.detail` in
  favour of `plannedActivityReference` and `performedActivity` (S).

### Surprises

- TrainingPeaks' pairing is summary-level only; interval structure lives in a separate plan-only
  blob.
- Both verifiable open-source strength apps keep targets on the logged set. If planning returns as
  "planned entry linked to actual entry", expect to want a frozen copy of the target or a reliable
  link, because set-level matching is the hard part.
- Compliance is mostly judged at session level: duration, distance, TSS, or "sets completed vs.
  planned" for TrainingPeaks strength. The research literature compares coach-intended vs.
  athlete-perceived session RPE and load (S). Per-set comparison mainly feeds in-app progression
  logic (M).

### Sources

- TrainingPeaks: https://github.com/TrainingPeaks/PartnersAPI/wiki/Workouts-Object ; compliance
  colours via search of https://help.trainingpeaks.com/hc/en-us/articles/204861204
- wger: https://raw.githubusercontent.com/wger-project/wger/master/wger/manager/models/log.py ,
  `.../slot_entry.py`, `.../session.py`
- Liftosaur: https://raw.githubusercontent.com/astashov/liftosaur/master/src/types.ts
- Garmin FIT: https://raw.githubusercontent.com/garmin/fit-javascript-sdk/main/src/profile.js ;
  https://developer.garmin.com/fit/file-types/activity (snippet only)
- Apple: https://developer.apple.com/documentation/healthkit/hkworkout/workoutplan.md
- FHIR (snippets): https://hl7.org/fhir/request.html , https://hl7.org/fhir/workflow.html ,
  https://hl7.org/fhir/careplan.html , https://jira.hl7.org/browse/FHIR-39101
- openEHR (snippets):
  https://build.fhir.org/ig/FHIR/openehr-base-ig/StructureDefinition-ACTION-definitions.html
- intervals.icu (snippets):
  https://forum.intervals.icu/t/how-to-check-if-a-calendar-event-is-completed-in-intervals-icu/106140 ,
  https://forum.intervals.icu/t/planned-events-not-pairing-with-activities-garmin-push-silently-skipped-after-reconnect/129203
- Hevy (third-party): https://www.mintlify.com/imalfect/hevy-http-mcp/api-reference/types/routines
- Zwift: https://github.com/h4l/zwift-workout-file-reference
- Strava: https://developers.strava.com/docs/reference/
- Sports science: https://pubmed.ncbi.nlm.nih.gov/24235774/ ,
  https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8897524/

## Report 2: general software and data modeling

Evidence key: **[V]** = confirmed from search-result extracts of the cited URL (no full page was
read; fetch was blocked for every host tried); **[M]** = recalled from memory; **[I]** = the
agent's inference.

**Bottom line:** no well-known argument was found for putting the plan/actual pair inside the
lowest-level value. Every precedent for pairing does it at record level, on a fixed vendor-defined
set of scalars. Everything that handles recurrence, relative scheduling or structural deviation
uses separate records or datasets.

### Where the split lives

| Source | Where the split lives | Link | Structural divergence |
|---|---|---|---|
| Fowler, *Analysis Patterns* ch. 8 | Two linked records: Proposed Action and Implemented Action as subtypes of Action [V]. Protocol is a template at the knowledge level [V, partly M]. | 0..1 to 0..1 association [V]; deviations are found by comparing the two objects [M]. | Yes. Unplanned actions and never-implemented (abandoned) proposals both exist [V, M]. |
| Fowler ch. 3, Observation/Measurement | A Measurement is one quantity; status and protocol sit on the observation, not in the quantity [M]. | n/a | n/a |
| MS Project | Paired fields on the task: Start / Baseline Start / Actual Start, and likewise finish, work, cost; Baseline1–10 [V]. | Same row; setting a baseline copies fields [V]. | No. Tasks without a baseline show "NA" [V]. Custom fields are not baselined [M]. |
| Primavera P6 | Separate dataset: the baseline is "a complete copy of a project plan" [V]. | Assigned to the project; activities matched by ID [V, M]. | Yes. |
| Jira | Hybrid: Original/Remaining Estimate are scalars on the issue; Time Spent aggregates child worklog records [V]. | Parent/child. | One scalar only. |
| iCalendar RFC 5545, Google Calendar | Template→instance: RRULE master plus override components. VTODO carries DUE and COMPLETED as paired fields [M]. | Same UID + RECURRENCE-ID [V]; Google uses `recurringEventId` + `originalStartTime`, stable if the instance moves [V]. | Yes. Any property can be overridden or the instance cancelled; unmodified instances are not stored [V]. |
| GTFS vs GTFS-realtime | Separate datasets. | `trip_id` plus `schedule_relationship` (SCHEDULED / ADDED / CANCELED) [V]. | Yes, both directions. |
| Budgeting (Hyperion; Kimball) | Scenario/Version dimension (Actual, Budget, Forecast) [V], or separate fact tables. | Shared conformed dimensions; drill-across [V]. | Yes. Grains may differ; Kimball consolidates into one table when drill-across is very common [V]. |
| SAP planned → production order | Two record types; conversion creates the production order and deletes the planned order [V]. | Reference kept on the production order [V, weakly]. | Yes; partial conversion exists [V]. |
| BPMN / Camunda | Definition→instance, with versioned definitions [V]. | Instance pinned to its definition version [V]. | Yes. |
| FHIR workflow | Definition / Request / Event resource families [V]. | Event `basedOn` Request; `instantiatesCanonical` to the Definition [V]. | Yes, all links optional. |
| Event sourcing | Command (intent) vs event (fact), separate messages [M]. | Correlation/causation id [M]. | Yes. |
| TrainingPeaks | Planned workout and completed activity are paired, with manual pair/unpair because auto-pairing is imperfect [V]. | Pairing; compliance compares only duration, distance, TSS [V]. | Yes; unplanned workouts show grey [V]. |
| Hevy | Routine (template) → workout (copy) [V]. | Write-back to the routine is an explicit "Update Routine / Keep Original" prompt [V]. | Yes. |

Bitemporal modeling does not bear on this: it holds two timelines for one fact, whereas plan and
actual are different facts [I]. The scenario/version dimension is the relevant idea from that area.

### Dominant pattern, and when field-level pairing is right

Separate records, either template→instance or two linked records, with an optional back-pointer on
the actual side. Field-level pairing works when all of these hold [I, from MS Project, Jira, VTODO,
Kimball]:

- the paired fields are a small, fixed, system-defined set of scalars;
- plan and actual share identity and grain (same task, one-to-one);
- the plan is a snapshot of the same record, not a generator;
- structural deviation is out of scope.

MS Project meets all four. GV fails the first (arbitrary user-defined typed attributes) and, with
recurrence and relative scheduling, the third.

### Strongest arguments

**For keeping the pair in the value [I]:**

- Alignment is free and exact: there is no matching problem. TrainingPeaks needs pairing UI
  precisely because separate records must be matched.
- Every attribute type gets target-vs-achieved with no parallel structure.
- Edits are single-record, so offline sync has no cross-record links to dangle.
- The commonest training deviation is same-shape ("planned 5×100 kg, did 4").

**Against [I]:**

- It forces plan and actual to share identity, cardinality, kind and time. It cannot express a
  substituted exercise or an extra set.
- It cannot express a plan that exists before any entry, which recurrence and relative scheduling
  require.
- "Planned or done" becomes inferred from null patterns in leaf values instead of being a fact
  about the entry. Fowler, GTFS and calendars all make it explicit status.
- Every type, query, FFI surface and sync merge pays the cost even when planning is unused.
- Even MS Project does not pair user-defined fields [M].

### Linkage guidance when plan and actual are separate

- **Copy-on-instantiate dominates.** Calendar exceptions, Camunda instances, Hevy workouts, SAP
  conversion and P6 baselines all copy; none keep a live reference to mutable plan content [V].
- **Pointer on the actual, optional.** FHIR `basedOn`, Google `recurringEventId`, GTFS `trip_id`
  all point from actual to plan, so unplanned actuals need no special case [V].
- **Key occurrences by (plan id, original slot), not current time.** RECURRENCE-ID and
  `originalStartTime` both do this [V].
- **Plan edits never rewrite existing actuals.** Camunda: running instances stay on their version;
  migration is explicit [V]. Google: "this and following" truncates the series with UNTIL and
  inserts a new series [V]. Hevy: structural write-back to the template is opt-in [V].
- **Materialize lazily.** Occurrences stay virtual until touched [V, Google].
- **Record skipped/cancelled explicitly** (Fowler's abandoned action, GTFS CANCELED, a cancelled
  instance) rather than inferring it from absence [V].
- **Compare at read time, at the coarsest shared grain** (Kimball drill-across; TrainingPeaks
  compliance) [V].

### Sources

- Fowler ch. 8: https://www.oreilly.com/library/view/analysis-patterns-reusable/9780134271453/ch08.html
- MS Project: https://support.microsoft.com/en-us/project/baseline-start-fields and
  https://support.microsoft.com/office/create-or-update-a-baseline-or-an-interim-plan-in-project-desktop-ae6fc31e-3c9e-40f9-8fd9-16f59f3e4650
- Primavera P6: https://docs.oracle.com/cd/F25599_01/English/User_Guides/p6_eppm_user/6687.htm
- Jira: https://confluence.atlassian.com/jirasoftwareserver0904/logging-work-on-issues-1188766437.html
- RFC 5545 RECURRENCE-ID: https://icalendar.org/iCalendar-RFC-5545/3-8-4-4-recurrence-id.html
- Google Calendar: https://developers.google.com/workspace/calendar/api/guides/recurringevents
- GTFS-realtime: https://developers.google.com/transit/gtfs-realtime/examples/trip-updates-full and
  https://support.google.com/transitpartners/answer/10106497
- Hyperion Scenario/Version: https://docs.oracle.com/cd/E36352_01/epm.1112/psb_user/ch01s03s09s01.html
- Kimball: https://www.kimballgroup.com/?p=19221 and https://www.kimballgroup.com/?p=15345
- SAP: https://help.sap.com/saphelp_46C/helpdata/EN/89/a42cec461e11d182b50000e829fbfe/content.htm
  and https://archive.sap.com/discussions/thread/1086146
- Camunda: https://docs.camunda.io/docs/components/best-practices/operations/versioning-process-definitions/
- FHIR: https://hl7.org/fhir/R4/request.html and https://hl7.org/fhir/workflow-extensions.html
- TrainingPeaks: https://support.myprocoach.net/hc/en-us/articles/360040273691
- Hevy: https://help.hevyapp.com/hc/en-us/articles/38387296276375-Update-Routine-vs-Keep-Original-Routine

**Not verified:** Fowler's exact wording on deviations and his ch. 3 material, VTODO DUE/COMPLETED,
the event-sourcing row, and the claim that MS Project does not baseline custom fields are all from
memory.
