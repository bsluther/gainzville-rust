# RFD 0003 plan: extract LiveStore's state machine for simulation

- Date: 2026-11-09
- Status: not started. **Do the commit sequence number work first** (RFD 3, Open: "Commit sequence
  numbers and a mutation log"). See [Why sequence numbers come first](#why-sequence-numbers-come-first).
- Covers: RFD 3's open item "`LiveStore` and deterministic simulation".
- Read first: `client/live.rs` (module docs and `subscribe`, `build_and_swap`, `swap_in`),
  [`docs/gvkit-migration/live-review.md`](../../gvkit-migration/live-review.md),
  the [sequence numbers comment](./comment-2026-11-02-database-engineer-sequence-numbers.md).

## Motivation

`LiveStore` holds the most concurrency-sensitive logic in the client, and it's the one part that
can't be run under a seed. Its correctness is about how steps from different actors interleave: a
build taking its snapshot, a write committing, a subscribe reading its first value, a swap. Today
the tokio scheduler and the connection pool decide that order. The LiveStore review found its
ordering bugs by inspection, and the tests reproduce the two known-bad orderings with
`#[cfg(test)]` pause hooks. Orderings nobody thought of aren't explored.

The goal is to put `LiveStore`'s rules under deterministic simulation **with real SQLite in the
loop**. This is not about swapping the backing or adding an in-memory mock. What needs to become
controllable is the interleaving, not the storage.

## How it exists now

One `Mutex<State>`, touched concurrently by:

- the refresh loop (a tokio task spawned in `LiveStore::new`, woken by the change broadcast or
  `rebuild`);
- subscribers (Swift's main thread, through `block_on(subscribe)`);
- handle drops (`LiveSubscription::drop`, from wherever Swift releases the handle).

Writers never touch `State`, but each commit changes what the next SQL read sees.

The code already has a regular rhythm: a short locked section that only reads or writes `State`,
then an await that does IO with the lock released, then another locked section.

A build (`publish_next_version` → `build_and_swap` → `swap_in`):

1. Lock: take a build id, mark it in flight.
2. IO: open a read transaction, load all entries, build the forest.
3. Lock: which subscriptions have no answer yet? If none, swap in under this same lock.
4. IO: answer those queries in the transaction; back to 3.

A subscribe:

1. Lock: join an existing subscription if there is one.
2. Lock: note which build is in flight.
3. IO: get the latest forest, answer the query on a pooled connection.
4. Lock: join if someone subscribed meanwhile; retry if the version moved or a build started in
   between; otherwise insert.

## The extraction

**The state machine is the locked sections.** Lift them out as methods on a plain struct: no
`Arc`, no `Mutex`, no `async`, no pool, no tokio. Each method is one atomic step. The IO between
steps belongs to whoever is driving.

A sketch of the shape as the code stands today (expect it to simplify after sequence numbers):

```rust
struct LiveState { version, forest, subs, next_id, building, next_build }

impl LiveState {
    // builds
    fn begin_build(&mut self) -> BuildId;
    fn try_finish_build(&mut self, build, forest, values)
        -> Result<Finished, Vec<ClientQuery>>;   // Err = subscriptions still unanswered
    fn fail_build(&mut self, build);

    // subscriptions
    fn join(&mut self, q: &ClientQuery) -> Option<Joined>;
    fn begin_first_read(&self) -> ReadTicket;    // what the read is taken against
    fn finish_first_read(&mut self, ticket, q, value) -> FirstRead; // Inserted | Joined | Retry
    fn release(&mut self, q: &ClientQuery, id: SubscriptionId);
}
```

- `Finished` carries the optional `LiveBatch` and anything the driver must act on (today: whether
  a reconcile build is needed).
- `try_finish_build` returning the unanswered queries keeps today's guarantee that a swap happens
  only when nothing is left to answer, without relying on a lock being held across two calls.
- The lazy forest load in `latest_forest` does IO and then conditionally publishes; it splits the
  same way (IO in the driver, an "offer this forest" step on the state).
- Every rule in the module docs lives in these methods and nowhere else.

**The driver is what's left of `LiveStore`,** with its public API unchanged. It owns the mutex,
pool, task, broadcast, `Notify`, the build log and the sink. Each method becomes: lock, call one
state method, unlock, do the IO the result asks for. The sink is still called while the driver
holds its lock, so "batch v reaches the sink before any `subscribe` can report v" stays true.
`gv-ffi` and GvKit shouldn't need to change.

## The simulation

A single-threaded loop holds a `LiveState` directly (no mutex) and a real SQLite database. A
seeded generator picks the next step from whatever is currently possible:

- commit an action (through the normal write path, with `SimIo`);
- begin a build and take its snapshot;
- answer one of the in-flight build's unanswered queries;
- try to finish the build;
- begin a first read, or finish one begun earlier;
- release a handle.

Each step runs to completion before the next is chosen, so the interleaving is the seed and a
failure replays from it.

**Oracle.** The simulation also plays the Swift consumer: it holds each first value and applies
batches in order. What that consumer holds must equal answering each subscribed query fresh
against the database. With sequence numbers this can be checked for every batch (the batch at
sequence s equals the answers at s); without them it only holds at quiet points. Secondary checks:
versions only increase, no value moves backwards, a released subscription gets no further updates.

Once this exists, the pause hooks (`pause_build_seeing`, `pause_next_subscribe`,
`panic_next_build`) and the tests built on them can be weighed for removal.

## Why sequence numbers come first

Most of the subtle rules exist because `Version` counts builds rather than commits: `read_during`,
the straddle check, the reconcile build, the `subscribe` retry. Extracting the state machine today
would faithfully encode those workarounds and then be rewritten. With a commit sequence, a read
ticket carries the sequence it was read at, `finish_first_read` and the swap compare sequences, and
`Retry` and reconcile should disappear. The state machine gets smaller before it's extracted, and
the oracle gets exact.

## Caveats and things to decide when picking this up

- **The driver isn't simulated.** `Lagged` handling, panic catching, lock use and the sink call
  stay covered by ordinary tokio tests. That's acceptable only if the driver ends up thin; if
  logic creeps back into it, the split has failed.
- **The simulation needs a file-backed WAL database with several connections,** because a build's
  snapshot must stay open while a write commits. An in-memory SQLite database won't give that
  isolation.
- **sqlx is async.** The loop can still run on a current-thread runtime and await each step to
  completion; determinism comes from having one step in flight at a time.
- **Where the simulation lives.** `integration-tests` alongside the existing generation-driven
  tests is the likely home. As of this writing the seeded `SimIo` loop drives only the Postgres
  server; the SQLite client tests use `SystemIo`, so this would be the client's first seeded loop.
- **A cheap precursor needs no refactor:** a property test that runs random actions, subscribes and
  drops against today's `LiveStore`, calls `sync()`, and checks the quiet-point oracle. It isn't
  deterministic in scheduling, but it exercises the oracle and the generators early.

## Done looks like

- `LiveState` (name open) is a plain synchronous struct holding all of the store's rules, with
  unit tests that need no runtime.
- `LiveStore` keeps its public API and holds no rules of its own.
- A seeded simulation drives `LiveState` against real SQLite with the oracle above, and a failing
  seed reproduces.
- `cargo test` passes from the workspace root.
