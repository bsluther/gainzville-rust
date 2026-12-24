# Actions and Queries

Actions and Queries are the two sides of the domain model's I/O contract.

**Actions** reify write intent — what a user or system wants to change. **Queries** reify read
intent — what a caller wants to know. Both are first-class values, not just function calls. That
makes them usable as units in authorization checks, simulation, logging, and subscription
registration (for the reactive iOS cache model).

## Quick Reference

| Component | Location | Role |
|-----------|----------|------|
| `Action` enum + structs | `core/src/actions.rs` | Named write intent; one struct per variant, enum for dispatch |
| Mutators | `core/src/mutators.rs` | Validate an action against current state; produce a `Mutation` |
| `Delta<M>` / `AnyDelta` | `core/src/delta.rs` | Typed (Insert/Update/Delete) and type-erased change records |
| `Mutation` | `core/src/delta.rs` | Bundles action + timestamp + `Vec<AnyDelta>` for apply/audit |
| `DeltaExecutor<M>` / `AnyDeltaExecutor` | `core/src/delta_executor.rs` | Write-path traits (core, DB-agnostic); apply a `Delta<M>` / `AnyDelta` |
| `SqliteDeltaExecutor` / `PostgresDeltaExecutor` | `gv-sql/sqlite/delta_executor.rs`, `gv-sql/postgres/delta_executor.rs` | Write `AnyDelta` to DB inside the current transaction |
| `Query` trait | `core/src/queries.rs` | Binds each question type to its `Response` type at compile time |
| `define_query!` macro | `core/src/queries.rs` | Declares one `gv-core` question: struct + derives + `Query` impl |
| `DomainQuery` set | `core/src/queries.rs` | What mutators and the server ask; answerable by SQLite and Postgres |
| `ClientQuery` set | `client/queries.rs` | What Swift subscribes to / reads; forest- or SQLite-backed per member |
| `QueryExecutor<Q>` | `core/src/query_executor.rs` | One impl per (executor, query) pair; SQL lives in `gv-sql` |
| `ForestExecutor` | `core/src/query_executor.rs` | Answers questions from the in-memory `Forest`; impls live in `gv-ui` |
| `DomainQueryExecutor` | `core/src/query_executor.rs` | Bound for the domain set; single bound used by all mutator signatures |
| `SqliteQueryExecutor` | `gv-sql/sqlite/query_executor.rs` | Holds `&mut SqliteConnection`; domain set + client-only SQL questions |
| `PostgresQueryExecutor` | `gv-sql/postgres/query_executor.rs` | Domain set only (`$1/$2` placeholders, `ANY($1)`) |

---

## Write Path

### Actions (`core/src/actions.rs`)

Each action is a named struct. The `Action` enum groups them for dispatch.

```rust
pub enum Action {
    CreateUser(CreateUser),
    CreateActivity(CreateActivity),
    CreateEntry(CreateEntry),
    MoveEntry(MoveEntry),
    DeleteEntryRecursive(DeleteEntryRecursive),
    CreateAttribute(CreateAttribute),
    CreateValue(CreateValue),
    UpdateEntryCompletion(UpdateEntryCompletion),
    UpdateAttributeValue(UpdateAttributeValue),
}

pub struct CreateEntry {
    pub actor_id: Uuid,
    pub entry: Entry,
}
```

- **One struct per variant.** Mutators name the specific struct, not the enum. The enum is for
  dispatch only.
- **`actor_id` lives in each struct** that needs it, not at the enum level. Not all actions
  carry a separate actor (e.g. `CreateUser` derives identity from the user itself).
- **`From<Struct> for Action`** impls on each variant for ergonomic construction:
  `client.run_action(CreateEntry::from(entry).into())`.

### Mutators (`core/src/mutators.rs`)

Mutators are free async functions that validate an action against current state and produce a
`Mutation`. They take an executor for reads, not a database connection or transaction directly —
sqlx types do not appear in their signatures.

```rust
pub async fn create_entry(
    executor: &mut impl DomainQueryExecutor,
    action: CreateEntry,
) -> Result<Mutation> {
    // Validate: check referenced activity exists, check permissions, etc.
    if let Some(activity_id) = action.entry.activity_id {
        if executor.execute(FindActivityById { id: activity_id }).await?.is_none() {
            return Err(DomainError::Other(...));
        }
    }
    // Produce delta.
    let insert_entry = Delta::Insert { new: action.entry.clone() };
    Ok(Mutation { action: Action::CreateEntry(action), changes: vec![insert_entry.into()], ... })
}
```

### Mutations and Deltas (`core/src/delta.rs`)

```rust
pub enum Delta<M> {
    Insert { new: M },
    Update { old: M, new: M },
    Delete { old: M },
}

pub enum AnyDelta {
    User(Delta<User>),
    Actor(Delta<Actor>),
    Activity(Delta<Activity>),
    Entry(Delta<Entry>),
    Attribute(Delta<Attribute>),
    Value(Delta<Value>),
}

pub struct Mutation {
    pub id: Uuid,
    pub timestamp: DateTime<Utc>,
    pub action: Action,
    pub changes: Vec<AnyDelta>,
}
```

`Delta<M>` is typed per model; `AnyDelta` erases the type for heterogeneous collections.
`Mutation` bundles user intent (`action`) with its effects (`changes`) for logging, sync, and
auditing.

### Apply (`core/src/delta_executor.rs`, `gv-sql/{sqlite,postgres}/delta_executor.rs`)

The write path is defined in core by two DB-agnostic traits:

```rust
pub trait DeltaExecutor<M> {
    async fn apply_delta(&mut self, delta: Delta<M>) -> Result<()>;
}

pub trait AnyDeltaExecutor {
    async fn apply_any_delta(&mut self, delta: AnyDelta) -> Result<()>;
}
```

`gv-sql` provides `SqliteDeltaExecutor` and `PostgresDeltaExecutor`. `AnyDeltaExecutor`
dispatches each `AnyDelta` variant to the matching `DeltaExecutor<M>` impl, and each
`impl DeltaExecutor<M>` holds the concrete INSERT / UPDATE / DELETE SQL — binding from the
model's `*Row` (`*Column`-typed fields), so leaf encoding lives in `gv-sql`, not at the bind
site. See [Boundary transformations](./boundary-transformations.md) for the `*Column` / `*Row`
layering.

### Full Write Flow (`client/client.rs`)

```rust
pub async fn run_action(&self, action: Action) -> Result<()> {
    let mut tx = self.pool.begin().await.db_err()?;
    let mut executor = SqliteQueryExecutor::new(&mut tx); // executor borrows tx

    let mx = match action {
        Action::CreateEntry(action) => mutators::create_entry(&mut executor, action).await?,
        // ... all variants
    };
    // executor borrow ends here; tx is usable again

    // Defer FK constraint checking until commit so delta order doesn't matter.
    sqlx::query("PRAGMA defer_foreign_keys = ON").execute(&mut *tx).await.db_err()?;

    let mut delta_executor = SqliteDeltaExecutor::new(&mut *tx);
    for delta in mx.changes {
        delta_executor.apply_any_delta(delta).await?;
    }
    tx.commit().await.db_err()?;
    let _ = self.change_transmitter.send(()); // notify subscribers
    Ok(())
}
```

The query executor wraps the transaction for reads inside the mutator. After the mutator returns,
Rust's borrow checker releases its borrow of `tx`, and the same transaction is reborrowed by
`SqliteDeltaExecutor` to apply deltas and commit. `.db_err()` is core's `DbErr` extension trait,
which boxes the sqlx error into `DomainError::Database` so the signature stays sqlx-free.

**Mutators check that what an action names exists.** Because foreign keys are deferred, a
violation surfaces at commit. There the database says only that some foreign key failed, which
can't be told apart from a mutator that wrote an inconsistent set of deltas, so it is reported as
`Database`. A mutator that checks the parent, owner or activity itself returns `Rejected(NotFound)`
with a message that names what is missing, and a foreign-key failure at commit keeps meaning a
bug. See "Reference checks" in `core/src/mutators.rs`.

---

## Read Path

### Query Trait (`core/src/queries.rs`)

```rust
pub trait Query: Clone + Debug + PartialEq + Eq + Hash + Send + 'static {
    type Response: Clone + Debug + PartialEq + Send + 'static;
}
```

A query is a question with a typed answer; nothing about SQL. The trait is **not sealed**:
questions answered from the forest that return UI types (`gv_ui::ChildSlots` → `Vec<ChildSlot>`)
are defined in `gv-ui`, which `gv-core` can't depend on. The `Eq + Hash` bounds are there because
a question is a subscription key. In `gv-core`, `define_query!` writes the struct, its derives, and
its `Query` impl:

```rust
define_query! {
    pub struct FindEntryById { pub entry_id: Uuid } => Option<Entry>
}
```

`gv-ui` writes the same three things out by hand.

**Where a question is defined** is set by who must see it: questions answered by a SQL executor
live in `gv-core` (`gv-sql` depends only on `gv-core`), including SQLite-only client questions such
as `RootEntriesInInterval`; forest-answered questions with UI answers live in `gv-ui`.

### Query sets: grouped by who can answer them

Each context has a hand-written, flat enum of the questions it accepts. A question several contexts
need is a plain variant in each set; **no set wraps another**.

```rust
// core/src/queries.rs — mutators and the server; every member answerable by SQLite and Postgres
pub enum DomainQuery {
    IsEmailRegistered(IsEmailRegistered),
    FindEntryById(FindEntryById),
    // ...
}

// client/queries.rs — what Swift sees
pub enum ClientQuery {
    ChildSlots(ChildSlots),
    RootEntriesInInterval(RootEntriesInInterval),
    FindEntryJoinById(FindEntryJoinById),
    // ...
}
```

Each set comes with a response enum (one variant per member, holding that question's answer type)
and one dispatch match:

- `DomainQuery::execute(&mut impl DomainQueryExecutor)`. `DomainQueryExecutor` is a
  blanket-implemented alias for `QueryExecutor<Q>` over the members. `DomainQuery` also has
  `From<Q>` impls.
- `ClientQuery::execute(&mut ForestExecutor, &mut SqliteQueryExecutor)` is **the backing decision**:
  each member's arm names the executor that answers it, and nothing else declares a backing.

A question that isn't in the domain set needs no Postgres impl, and the compiler asks for an impl
only where a set requires one.

**FFI.** `gv-ffi/src/types.rs` restates each question as `#[uniffi::remote(Record)]` and each set
and response as `#[uniffi::remote(Enum)]`, the same way it restates actions, so `gv-core` never
depends on uniffi. A mismatch with the Rust definition is a compile error. Doc comments here reach
Swift, so they describe what a caller needs; implementation notes stay on the Rust definitions.

Adding a client question touches these places:

1. Define it: `core/src/queries.rs` or `gv-ui/src/queries.rs`.
2. Answer it: a `QueryExecutor` impl, on `ForestExecutor` in `gv-ui` or on each required backend in
   `gv-sql`.
3. Add it to the set in `client/queries.rs`: the enum, the response, and its arm in `execute`.
4. Declare it to the FFI in `gv-ffi/src/types.rs`: the record, and both `ClientQuery` enums.
5. Regenerate the bindings, then add a GvKit key in `swift-app/Gainzville/GvKit/`.

### `QueryExecutor<Q>` Trait (`core/src/query_executor.rs`)

```rust
#[allow(async_fn_in_trait)]
pub trait QueryExecutor<Q: Query> {
    async fn execute(&mut self, query: Q) -> Result<Q::Response>;
}
```

The trait is **generic over the query type** rather than having a single generic method. This is
intentional — see Design Decisions below.

`DomainQueryExecutor` is a marker trait alias combining
`QueryExecutor<Q>` for every member of the domain set. Mutators take
`executor: &mut impl DomainQueryExecutor` — a single clean bound that means "can answer any domain
question".

### DB-Specific Executors (`gv-sql/sqlite/query_executor.rs`, `gv-sql/postgres/query_executor.rs`)

```rust
pub struct SqliteQueryExecutor<'c> {
    conn: &'c mut SqliteConnection,
}

impl<'c> SqliteQueryExecutor<'c> {
    pub fn new(conn: &'c mut SqliteConnection) -> Self { Self { conn } }
}

impl QueryExecutor<FindEntryById> for SqliteQueryExecutor<'_> {
    async fn execute(&mut self, query: FindEntryById) -> Result<<FindEntryById as Query>::Response> {
        sqlx::query_as::<_, EntryRow>("SELECT ... FROM entries WHERE id = ?")
            .bind(query.entry_id)
            .fetch_optional(&mut *self.conn)
            .await?
            .map(|r| r.to_entry())
            .transpose()
    }
}
// ... one impl per query type
```

`SqliteQueryExecutor` holds a `&mut SqliteConnection`. Since `Transaction<'_, Sqlite>` derefs to
`SqliteConnection`, a single struct handles both standalone reads and transaction-scoped reads:

```rust
// Standalone read:
let mut conn = pool.acquire().await?;
let mut executor = SqliteQueryExecutor::new(&mut *conn);

// Transaction-scoped (inside run_action):
let mut tx = pool.begin().await?;
let mut executor = SqliteQueryExecutor::new(&mut *tx); // deref at construction
```

`PostgresQueryExecutor` mirrors this structure for the domain set; the only differences are
`PgConnection` instead of `SqliteConnection` and `$1`/`$2` parameter placeholders instead of `?`.
It does not implement client-only questions (`RootEntriesInInterval`).

The return type of each impl uses the associated type form (`<QueryStruct as Query>::Response`)
rather than the concrete type. This ensures the impl stays synchronized with the question's
declaration — if the response type ever changes, the body breaks at the impl site rather than
silently returning the wrong type.

---

## Design Decisions

### 1. Unsealed `Query`, closed sets

`Query` used to be sealed so every query lived in `gv-core` and one `AnyQuery` enum stayed
complete. That forced every executor to answer every question (a client-only question needed a
dead Postgres impl) and kept UI-typed questions out. Now exhaustiveness comes from each set enum,
"where can it run" from the executor each set dispatches to, and the dependency graph keeps the
domain set to `gv-core` questions. Trade-off: any crate can define a question; review happens at
set membership instead.

### 2. Macros over one declarative list per set

Membership is declared by the context (one list per set), not by tags on each question: the
questions live in several crates, and `macro_rules!` can't gather tags across crates. The list
doubles as the documentation of what a context accepts.

### 3. Per-query executor impls (vs. a monolithic Reader trait)

The old `Reader<DB>` trait had one method per query (20+ methods). The per-query impl approach:
- Co-locates each query's SQL with its type in the db crate
- Requires no central trait to keep synchronized across backends
- Enables per-executor query subsets: if a query type has a `PostgresQueryExecutor` impl but
  no `SqliteQueryExecutor` impl, any attempt to execute it via SQLite fails at compile time

### 4. `QueryExecutor<Q>` generic over Q (vs. a single-method generic trait)

This design is inspired by [Tower's `Service` trait](https://tokio.rs/blog/2021-05-14-inventing-the-service-trait).
Tower parameterizes over the request type — `impl Service<HttpRequest> { type Response = HttpResponse }`
— so the compiler knows concretely what response type a given service produces for a given request.
We want the same property inside `core`: `FindUserById` should statically return `Option<User>`.

The alternative would be to merge the executor and query into a single trait:

```rust
#[allow(async_fn_in_trait)]
pub trait ExecutableQuery<Request> {
    type Response;
    async fn execute(req: Request) -> Result<Self::Response>;
}
```

But `core` cannot implement this — `core` defines the request-to-response connection, but doesn't
know how to execute. Moving the impl to the DB crate breaks the connection: consumers lose the
compile-time guarantee that `FindUserById` returns `Option<User>` unless they're already coupled
to a specific executor.

The solution is the split:
- `Query` (in `core`) — declares the request→response association once, in the crate that defines the question
- `QueryExecutor<Q>` (in `core`) — the execution interface, generic over Q so each DB crate can impl it per query

A single-method approach — `trait QueryExecutor { async fn execute<Q: Query>(&mut self, Q) }` —
cannot narrow the bound in a concrete impl. You cannot write
`impl QueryExecutor for SqliteQueryExecutor { async fn execute<Q: Query + SqliteSpecific>(...)` —
the impl must satisfy the trait for *all* `Q: Query`, not a subset.

The parameterized trait allows each `impl QueryExecutor<ConcreteQuery> for SqliteQueryExecutor`
to contain exactly the SQL for that query, with no dispatch overhead or runtime type erasure.
`DomainQueryExecutor` recovers the ergonomic single-bound callsite.

### 5. `Reader<DB>` fully retired

`Reader<DB>` required `sqlx::Database` and `sqlx::Connection` in core's public API surface.
After the migration, core exports `Query`, `QueryExecutor<Q>`, `DomainQueryExecutor`,
`DeltaExecutor<M>`, `AnyDeltaExecutor`, and domain types. The concrete executors and all SQL live
in `gv-sql`; `gv-core` has **zero `sqlx` dependency** (`cargo tree -p gv-core | grep sqlx` →
nothing).

`DomainError::Database` is now `Box<dyn std::error::Error + Send + Sync>` rather than
`sqlx::Error`. The `DbErr` extension trait (`core/src/error.rs`) boxes any concrete backend error
into that variant at the call site, so core never names a sqlx type. See
[Boundary transformations](./boundary-transformations.md).

---

## What's Planned / Deferred

**FFI dispatch**: Swift sends `ClientQuery` values to the live store (`live_subscribe`,
`live_read`). `DomainQuery` doesn't cross the FFI: it's for mutators and the server. Each set's dispatch is a `match` with no wildcard arm, so the compiler checks it covers every
member. See
[Boundary transformations](./boundary-transformations.md) for how domain types cross the FFI
boundary as uniffi remote types.
