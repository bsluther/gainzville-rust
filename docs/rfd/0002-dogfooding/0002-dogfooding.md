# RFD 0002: Dogfooding

- State: discussion
- Linear: [GV-76](https://linear.app/gainzville/issue/GV-76)

## Latest / lean (2026-12-25): the first milestone

The [2026-10-10 lean](#earlier-lean-2026-10-10) stands: the SQLite file is the archive, data moves
forward only, and the phone runs tagged releases. This section adds a first milestone and the
mechanisms behind it. It folds in the six comments
([data-safety](./comment-2026-10-10-data-safety.md),
[future-self](./comment-2026-10-10-future-self.md),
[platform](./comment-2026-10-10-platform.md),
[scope-minimizer](./comment-2026-10-10-scope-minimizer.md),
[skeptic](./comment-2026-10-10-skeptic.md),
[testability](./comment-2026-10-10-testability.md)) and a discussion on 2026-12-24 and 25.

### Why now, and what it is for

Dogfooding carries a feeling of "get the model right before real data goes in". The milestone
exists to remove that feeling: schema changes should be safe and well-defined, even where they
aren't cheap.

- **A wrong shape is recoverable.** A migration can fix it. Additive changes are close to free, a
  lossless reshaping costs one transform and one test, and a change to JSON inside a column needs
  a little more care (see [one data version](#4-one-data-version)).
- **Information that was never recorded is not recoverable.** No migration brings back the exact
  time of a set if only the workout's range was stored. So the pressure to get it right belongs
  on what is captured, more than on the model's shape.
- **Schema changes are cheapest before sync.** With one device and no mutation log there is one
  database to migrate. Later there are clients on different versions, and a log whose action
  shapes are part of its format ([RFD 4](../0004-actions/0004-actions.md)). That suggests the
  order: dogfooding, then the larger model changes (categories, splitting start, end and duration,
  action shapes), then sync.

On the [skeptic](./comment-2026-10-10-skeptic.md)'s case for waiting:

- The plan/actual question it wanted settled first is partly settled. The attribute-level split
  was removed on 2026-12-11 ([RFD 1](../0001-plan-actual/0001-plan-actual.md)), by the first
  migration that drops a column, with no real data at stake.
- The model changes still to come are the reason to have this machinery.
- The migration chain is not kept forever. There is one user, so fixtures and transforms older
  than the oldest backup worth keeping can be deleted.

### The milestone

Ordered roughly by risk removed for the effort.

#### 1. Dev and release builds are separate apps

- The Debug configuration gets a `.dev` suffix on its bundle ID. The two then install side by side,
  each with its own data, so a dev run can never open or wipe the real database. Today both
  configurations use `com.gainzville.Gainzville`.
- They look different, so it is obvious which one is open: a second app icon and a display name
  for dev, and a badge in the app's header on dev builds.
- Settings shows the release tag and commit. A build made from an untagged commit shows as such.

#### 2. Copy before migrating

- If migrations are pending at startup, the client writes a dated copy with `VACUUM INTO` before
  running them. An upgrade then never works on the only copy.
- A failed migration shows an error screen. Today `try! makeCore()` crashes on every launch.
- The copies go in a `backups` folder under the app's Documents, and all of them are kept.
  Migrations only happen at releases, so the files are few and small. Pruning is by hand.
- They guard against a bad migration, not against deleting the app, which removes them too.
  Exports cover that. Settings lists them, and any one can be exported.

#### 3. Export from Settings

- A button runs `VACUUM INTO` and hands the file to the system file exporter, saved to iCloud
  Drive. This needs no iCloud entitlement, and it is copy-only by construction.
- The filename carries the date and the data version.
- A [receipt](#7-dry-run-on-real-data) is written beside it.
- Settings shows when the last backup was made.
- Restore one backup for practice before trusting the setup, with the
  [restore script](#9-restore-by-script).

#### 4. One data version

There are two layers of shape:

- **The SQL schema.** sqlx already records every applied migration.
- **JSON inside columns** (attribute values and configs, serialized from Rust types). Nothing
  tracks these. Renaming an enum variant leaves the schema identical and old rows undecodable.

One number covers both, by a rule: **a change to a stored JSON shape is a migration too, in the
same ordered list.** SQLite's JSON functions can do most renames in SQL. A step written in Rust is
added when the first change needs one, not before. The migration list is then the data version.

Two tests back the rule, since discipline alone isn't enough:

- **A shape snapshot.** For each Rust type stored as JSON, one example per variant is serialized
  and compared with a checked-in file. A changed shape fails at the moment of the change, and
  updating the file is the signal that a migration is owed.
- **The fixture test** in [item 6](#6-a-fixture-per-release).

Neither catches a change of meaning under the same shape (a field that was kilograms and is now
pounds).

Separately, a **metadata row**: one row for the whole database with the release tag and commit
that last wrote it, and when. It answers "what wrote this file" for a backup found a year later.
It is a convenience; the rule above is what matters.

The release string comes from `git describe --tags --dirty`, embedded in the Rust core at build
time. The core writes the metadata row, so it has to know its own release, and Swift reads the
same string for Settings. A release built from uncommitted changes shows as `v0.3.0-dirty`.

#### 5. A whole-database check

- Decode every row and test the invariants. Run it after each migration and fail loudly, where
  today a value that no longer decodes shows as an empty list.
- The same checker serves the simulation ([RFD 5](../0005-testing/0005-testing.md)). Today the
  invariants are mostly prose.

#### 6. A fixture per release

- At each release tag, that release's code generates a small database from seeded sample data
  (not personal data) and the file is committed. It covers every attribute type and every variant
  of every stored JSON type, plus sequences, sets and templates.
- It is frozen because later code can only generate current-shaped data.
- Fixtures are binary `.sqlite` files beside the migration test (for example
  `client/tests/fixtures/`). The binary is what the release actually wrote; a SQL dump would diff
  better but is a re-encoding. They aim for coverage, not volume, so a few hundred rows each.
- A command generates the fixture, as a step in the release checklist.
- One test copies every fixture, migrates it to head, and runs the whole-database check.
- "Read any version" means this: migrates to head. Opening a file with the release that wrote it
  is not a goal.
- Run it locally before tagging. There is no CI yet, and a workspace `cargo test` needs a live
  Postgres.

#### 7. Dry run on real data

A command on the Mac takes a backup, migrates a copy, runs the whole-database check, and prints
counts from before and after.

**The counts are a SQL view inside the database,** created and updated by migrations. Current code
can't count a file from before a migration, because its queries expect the current schema. A view
travels with the file, so each schema version carries its own definition of how to count itself
and any code version can read it. This is the one place that bypasses the Rust model, so it stays
simple:

- Activities, attributes and attribute values, as totals. Values are there because a migration of
  JSON shapes could drop them while every entry survives.
- Template entries, as a total.
- Logged entries per month, by each entry's own start time, falling back to its end time, then to
  a "no date" bucket. There is no walk up to the root, and nothing goes uncounted.

Counts only show missing rows. A value that is present but no longer decodes is the
[whole-database check](#5-a-whole-database-check)'s job.

How the counts are compared:

- **Across one migration** the counts must match exactly, unless the migration says otherwise. A
  migration that deliberately changes what is counted updates the view in the same migration and
  says so in its header comment. The dry run shows the difference with that comment, to be judged
  by hand. In the fixture test, each such migration gets an explicit exception.
- **Across two backups** a past month's count going down is flagged to look at, not failed, since
  entries can be deleted or moved.
- **Against the receipt.** The receipt is a small text file written at export with the view's
  output, the release tag and the date. Counts recomputed by current code should match it. A
  mismatch means current code reads the file differently from the code that wrote it, which
  fixtures can't show for real data.

Computing is the authority, because a query can't drift from the file. The receipt is a witness,
and it is readable with no tooling.

#### 8. Releases

- A release is a git tag, built with the Release configuration under the real bundle ID.
- It is installed from Xcode with a Release scheme, the same way dev builds reach the phone now.
- TestFlight is deferred. It would add installing without the Mac and a history of builds, and it
  needs an upload step and a new build every 90 days.
- Build numbers stay as they are until TestFlight, which is what requires them to increase. The
  `git describe` string from [item 4](#4-one-data-version) is what identifies a build.

#### 9. Restore by script

Restore is rare and deliberate, so it is a script on the Mac, not a screen in the app.
`xcrun devicectl` can copy files to and from an app's data container by bundle ID.

1. Copy the phone's current database off first, with its `-wal` and `-shm` files, as the safety
   copy.
2. Run the [dry run](#7-dry-run-on-real-data) on the backup to be restored.
3. With the app closed, remove the three files on the phone and copy the backup in.

Removing the sidecar files matters: left behind, they would be applied to the restored database.

### Deferred

- Automated or scheduled backups.
- The human-readable export. The receipt covers a small part of it.
- Backward migrations.
- CI.
- TestFlight.
- An import action in the app. It is likely needed with TestFlight, where container access from
  the Mac probably isn't available.

### Also wanted, not part of the milestone

- **Standard-library seeding.** It re-creates deleted items on every launch. It should become a
  versioned step that runs once per library version, so that deletions stick.
- **Recording more than the model uses**, such as timestamps on rows, given that uncaptured
  information is the unrecoverable kind. The time zone an entry was logged in is one such case:
  [RFD 6](../0006-entry-time-zones/0006-entry-time-zones.md).

### Open

- Whether `devicectl` can reach the container of a Release-configuration build. It has been
  checked to offer the copy commands, not tried on the real build. As far as is known it depends
  on development signing, which Xcode installs have.

## Earlier lean (2026-10-10)

Summary of three voice notes:
[transcript 1](./source-2026-10-09-transcript-1.md),
[transcript 2](./source-2026-10-10-transcript-2.md),
[transcript 3](./source-2026-10-10-transcript-3.md).

### Objective

Make GV my system of record for training, replacing Obsidian: actually using the data, not just
entering it. That needs two things:

- **Durability plus recoverability.** Trust that the data is safe and that I can always get it
  back. Durable but unreadable is worthless.
- **Painless upgrades.** Moving to a new release keeps my data with no effort, so daily use and
  ongoing development can coexist.

Ergonomics (userland features) also matter but are out of scope here.

### Shift since 2026-10-02

The [background](#background-2026-10-02) proposed two snapshots: A (full-fidelity, encoded) and
B (human-readable). The notes move toward **the SQLite file itself as the full-fidelity
snapshot**:

- It round-trips by definition. There's no new translation boundary where things can go wrong.
- A human-readable form can always be generated later from the data plus a program that reads
  it. Losing that program is a to-do, not data loss.
- A human-readable export (Markdown/YAML in iCloud) still appeals as the ultimate fallback,
  since it mirrors what I have in Obsidian today, but it's now secondary.

### Requirements

1. **Versioned data.** The database records its data version, and the code knows every version.
   Given any historical file, I know which release can read it. Today a three-month-old file
   would mean hunting for the commit that wrote it.
2. **Transforms between versions.** Always forward to the latest, in a principled way. Backward
   would be nice but may be lossy.
3. **Automatic migration on upgrade.** A new release migrates my existing data on its own.
4. **Backups to iCloud.** Copy-only: never overwrite, prune by hand. Weekly or daily. Manual is
   acceptable to start (losing a week beats losing a year), but the lean is to automate.
5. **Releases.** The build on my phone is always a tagged release that satisfies these
   properties, never whatever dev build happened to be installed. CI on main or on release tags
   enforces them: every release reads and migrates every prior data version.

### Breakdown into work

From transcript 3:

- Release process: tags plus a CI gate.
- Data versioning: any version is identifiable and readable.
- Version transforms: tested for every release against every prior version.
- Backup: get the SQLite file from the app into iCloud, manual first, then automated.
- Later, optional: human-readable export.

### Options and scope

Axes still open, with the notes' lean where there is one:

- **Archive format:** SQLite file only (lean) / SQLite plus human-readable export / a custom
  encoded snapshot (background's Snapshot A).
- **Version mechanism:** sqlx schema migrations alone / an explicit data version plus transforms
  that also cover data inside columns (e.g. attribute value shapes) and invariants.
- **Direction:** forward-only (lean, minimum) / bidirectional.
- **Backup trigger:** manual export / scheduled / on launch or on change.
- **Scope of the first milestone:** smallest is tagged TestFlight releases + migrations tested in
  CI + a manual copy to iCloud. Fuller adds automated backups, validated restore, and the
  human-readable export.

### Current state

- The SQLite client runs embedded, forward-only sqlx migrations at startup
  (`gv-sql/sqlite/migrations`, five so far), and sqlx records applied ones in
  `_sqlx_migrations`. So schema versioning partly exists already.
- Not covered: changes to data inside columns, domain invariants, and any test that an old
  database migrates. The dev build's database is wiped when features change.

### Open questions

- Is the SQLite file enough as the long-term archive, or is a format independent of SQLite and
  the schema still wanted?
- What does "read any version" mean: open and migrate to head, or also open with the release
  that wrote it?
- Where do CI's per-version fixture databases come from (generated data, not personal data) and
  where do they live?
- Is the human-readable export in or out of the first milestone?
- Carried over: backup frequency and location; dev vs real build separation.

## Background (2026-10-02)

Originally `docs/durability-and-dogfooding.md`, moved here unchanged apart from heading levels and
link paths.

### Goal

Live in GV: log real training in it and tune it to how I actually train. Today training is
logged in Obsidian. GV is an Xcode dev build whose database gets wiped whenever features change,
and there's no way to evolve the schema or data.

### Principle (lean)

During development, durability comes from snapshot + restore, not sync.

The alternative is treating sync as the durability layer. The downside is that sync bugs then
become data corruption, copied to every replica.

### Snapshot A: full fidelity

- Fully encoded and machine-readable; must round-trip.
- Versioned, with vN → vN+1 upgrade steps for model changes.
- Restore validates (domain validation + invariants) before replacing anything.

### Snapshot B: human readable

- The one that gives the most peace of mind: readable text files even if the code is forgotten
  or broken.
- Does not round-trip. Example: fractional indices. The text only keeps order, so re-importing
  creates new indices. Nested sequences and sets may also render ambiguously.
- Weaker property that is testable: Readable → GV → Readable.
- Format design is set aside for now.

### Builds and the dev loop

- Two apps with separate bundle IDs, so their data is separate:
  - **Dev**: wipeable; dummy data, or a copy of real data restored from Snapshot A.
  - **Real**: holds my data; never wipes.
- The real build is distributed via TestFlight internal testing (paid account, no App Review,
  builds expire after 90 days, data persists across updates).
- Rolling snapshot history stored outside the app container (deleting the app deletes its
  database).
- Optional: a local mutation log as an audit trail, not used for restore.

### Sync (later)

Candidates:

- Convex. See [convex-evaluation.md](../../convex-evaluation.md).
- Custom sync on Postgres.
- Custom sync on multitenant SQLite or Turso (the Rust rewrite of SQLite).

### Rejected

- Obsidian as the source of truth, with GV as a read-only copy built by import. Writes would
  never happen in GV, so it doesn't amount to living in GV.

### Open questions

- Snapshot frequency.
- Snapshot location (iCloud Drive app folder vs. Files).
- Readable format design.
