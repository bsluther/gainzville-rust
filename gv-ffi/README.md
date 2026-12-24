# gv-ffi

UniFFI bridge crate that exposes the Gainzville Rust core to Swift. Zero business logic lives here — it is a thin synchronous wrapper around `gv_sqlite::SqliteClient`.

## Rebuilding for the Swift app

Two scripts, run from the workspace root:

```sh
./scripts/regen-bindings.sh      # the exported API changed: regenerate bindings, then rebuild
./scripts/rebuild-xcframework.sh # implementation-only change: rebuild without regenerating
```

`regen-bindings.sh` builds a debug dylib, runs `uniffi-bindgen` on it, and copies `gv_ffi.swift`, `gv_ffiFFI.h` and `gv_ffiFFI.modulemap` into `swift-app/`. Both scripts then build the release dylib for each Apple target and call `scripts/assemble-xcframework.sh`, which wraps them as `GvFfi.framework` (a dynamic framework) inside `swift-app/Frameworks/GvFfi.xcframework`. Xcode picks up a replaced XCFramework on its next build.

When to use which, and how to verify the app afterwards: `swift-app/SWIFT-APP.md`. Why a dynamic framework and not a static library: `docs/swift-architecture/rust-core-dynamic-framework.md`.

## Architecture

Swift calls into Rust from its own thread pool with no tokio context. The bridge solves this with a single static multi-threaded tokio runtime (`LazyLock<Runtime>`). All `#[uniffi::export]` methods are **synchronous** at the FFI boundary; async work is driven internally via `RUNTIME.block_on(...)`. This is the same pattern used by Element X (Matrix), Mozilla Firefox, and Bitwarden.

```
Swift (any thread)
    │  synchronous call
    ▼
GainzvilleCore (uniffi::Object)
    │  RUNTIME.block_on(...)
    ▼
SqliteClient  ──►  SQLite (tokio + sqlx)
    │
    └──► LiveStore  ──►  listener.on_batch(batch)  ──►  Swift callback
```

## API surface

```swift
// Initialise with path to SQLite file.
GainzvilleCore(dbPath: String, actorId: String)

// Register the one batch listener, before the first subscribe.
func setLiveListener(listener: LiveListener)

// Subscribe: the first value now, later values in batches. Releasing the handle unsubscribes.
func liveSubscribe(query: ClientQuery) throws -> LiveSubscribed

// Answer once against the latest version.
func liveRead(query: ClientQuery) throws -> ClientQueryResponse

// Write. Returns at commit; the batch reflecting it arrives afterward.
func runAction(action: Action) throws
```

The app doesn't use these directly: `swift-app/Gainzville/GvKit/` wraps them in `@GvQuery` hooks and write helpers. See `swift-app/SWIFT-APP.md`.

## FFI types

| Rust type     | Swift type        | Notes                                      |
|---------------|-------------------|--------------------------------------------|
| `FfiActivity` | `struct FfiActivity` | `Equatable`, `Hashable`, memberwise init |
| `FfiAction`   | `enum FfiAction`  | Currently: `.createActivity(FfiCreateActivity)` |
| `FfiError`    | `enum FfiError: Swift.Error` | `.generic(message: String)`     |

All `Uuid` fields are `String` at the boundary. `DateTime<Utc>` will be `Int64` (ms) when added.

## SQLX offline mode

Not required. `gv_sqlite` uses the runtime sqlx APIs (`sqlx::query_as::<_, T>(...)`) rather than compile-time checked macros, so no `.sqlx/` cache is needed for iOS cross-compilation.

## Current limitations / open work

- **Read path is live SQLite** — `getActivities()` re-queries the database on every call. The planned `AppState` in-memory cache (see `docs/swift-architecture/design.md`) will make reads allocation-free and eliminate DB round-trips.
- **Action coverage** — only `CreateActivity` is wired up as a PoC. Remaining `Action` variants need corresponding `FfiAction` cases and conversion logic in `types.rs`.
- **`DomainError::Database(sqlx::Error)`** — core's error type wraps a sqlx type, violating the "no sqlx in core public API" principle. The FFI boundary absorbs this by converting to `FfiError::Generic(String)`, but the underlying issue should be fixed in `core`.
- **No `Temporal` / `Position` in FFI types** — `Entry` is not yet exposed; the full `FfiEntry` / `FfiEntryJoin` types need design decisions about how `Temporal` (a rich enum) maps across the boundary.
