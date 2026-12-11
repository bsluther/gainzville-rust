# Source: Arbitrary trait discussion, 2026-12-11

Summary of a discussion between the author and an agent on whether `generation`'s `Arbitrary`
should be a trait. The author's points are marked; the rest is the agent's analysis. Counts are
grep-based, taken at `4b3bb44`. Nothing was built or run. The same discussion also covered the
`Query` trait; that part is left out here.

Two posts framed it:

- matklad, [Code Smell: Concrete Abstraction](https://matklad.github.io/2020/08/15/concrete-abstraction.html),
  read in full from the blog's source repository.
- Casey Muratori, [Semantic Compression](https://caseymuratori.com/blog_0015). The host was outside
  the session's network allowlist, so its points are from the agent's memory, not a fresh read.

---

## 1. The question

- **Author:** give an argument for or against `Arbitrary` being a trait, using the two posts.
- **Agent:** it shouldn't be one as it stands. Almost nothing is generic over it, so it works as a
  naming convention, not an abstraction.

## 2. The concrete-abstraction test

matklad: a trait makes sense only if some part of the program is generic over `T: Trait`. If every
call names a concrete type, plain functions do the same job and "the code will be essentially the
same."

| | Count |
|---|---|
| `Arbitrary` impls | 34 |
| `ArbitraryFrom<T>` impls | 6 |
| `ArbitraryFromMaybe<T>` impls | 0 (dead; [generation architecture](../../generation-architecture.md) already says to delete it) |
| Call sites | 84 |
| Call sites generic over `T: Arbitrary` | 1 |
| Call sites generic over `ArbitraryFrom` | 0 |

- The one generic use is `HegelHarness::arbitrary<T: Arbitrary>`
  (`integration-tests/tests/property_tests.rs`), called twice. It saves typing
  `Entry::arbitrary(&mut h.rng, &h.ctx)`.
- There are no blanket impls, no derive, and no generic runner. Those are what justify `Arbitrary`
  in proptest and quickcheck, where the test runner is generic over the input type.

## 3. The trait family has the shape of matklad's case study

His rust-analyzer example: `Conv`, then `ConvWith<CTX>` once conversions needed context, then
accidental variation in how the context was passed. He replaced it with plain functions.

- **Three traits for one idea:** `Arbitrary`, `ArbitraryFrom<T>` when generators needed input,
  `ArbitraryFromMaybe<T>` when they might fail.
- **Arguments in type parameters:** `ArbitraryFrom<&[FractionalIndex]>`,
  `ArbitraryFrom<&NumericConfig>`. The architecture doc records the earlier
  `ArbitraryFrom<(&[Uuid], &[Activity], &[Entry], &[Attribute])> for Action` as a pain point.
- **One slot per type:** a trait allows one generator per type, but the generators are not
  canonical. `impl Arbitrary for Option<Position>` means "root half the time, otherwise a child of
  a non-template sequence". That is a policy, and it also blocks a future blanket
  `impl<T: Arbitrary> Arbitrary for Option<T>`.
- **Names that hide meaning:** `Entry::arbitrary` never produces a template or `display_as_sets`.
  The TODO on `Temporal` wants a second, ordered variant. Functions could carry specific names
  (`log_entry`, `temporal_ordered`).

Muratori's rule, as remembered: write the concrete code first, extract only when a second real use
exists, and judge the abstraction by whether the code got smaller. Here the trait came first and
the generic consumers never arrived.

## 4. The case for keeping it

- **Orphan rule:** `Entry`, `Uuid` and `DateTime<Utc>` live in other crates, so matklad's "replace
  with inherent methods" doesn't apply. The trait is the only way to get `Type::arbitrary` syntax.
  The alternative is free functions.
- **Uniformity:** one predictable name across 34 types, familiar from proptest.
- **Migration cost:** cheap to keep; replacing it touches 84 call sites.

## 5. The author's reason for asking

- **Author:** the motivation is leaning into PBT, for example round-trip tests. Some `Arbitrary`
  impls mix generating random values of a type with picking values from the model (an owner id from
  the owners that exist). The idea: generators that need references take them, or whatever other
  context they need, as arguments, and the caller picks from the model. That doesn't fit a trait,
  because the arguments vary per generator. So maybe drop the traits and write functions that do
  what is needed. The trait was copied from Turso; unsure whether their use has more justification.
- **Agent:** agreed, and this is a stronger reason than the ones in section 2.

### Finding: the mixing weakens the existing round-trip test

`entry_round_trip` uses `SimulationContext::default()`, which has an empty model. With an empty
model `Entry::arbitrary` (`generation/entry.rs`) always produces:

- `activity_id: None`, because there are no activities to choose from.
- `position: None`, because there is no parent to choose and `Option<Position>` returns early.
- `name: Some(..)`, because the name is `None` only when an activity was chosen.

So the test never round-trips a `Position`, a `FractionalIndex`, an activity reference, or a
missing name. From reading the code; not confirmed by running. This bears on the RFD's row
round-trips entry in the walkthrough ("one property per model using the existing generators"), and
it is the kind of gap the sometimes counters are meant to catch.

### What Turso has that GV doesn't

Read from `sql_generation/generation/` on Turso's main branch, 2026-12-11 (`mod.rs`, `expr.rs`,
`table.rs`, `query.rs`, `predicate/mod.rs`).

- **Blanket impls:** `impl<T: Arbitrary> Arbitrary for Box<T>`, the same for `Option<T>`, and
  `ArbitraryFrom<A> for Vec<T>`. They serve a recursive SQL AST, so the trait is used generically.
- **A uniform world:** every generator reads the same thing (`Vec<Table>`), so one context fits
  all of them. `GenerationContext` has more than one implementor.
- **The same strain:** five traits (`Arbitrary`, `ArbitrarySized`, `ArbitraryFrom`,
  `ArbitrarySizedFrom`, `ArbitraryFromMaybe`) and impls such as `ArbitraryFrom<(&T, A, bool)>`.
- **No model-free use:** they don't test single values in isolation, so they never need a generator
  without the model.

GV's domain is flat and each generator needs different references, so neither justification
carries over.

## 6. Sketch: two layers

Decision 1 in the architecture doc moved generators to reading `context.model()` because threading
slice tuples through every call site was painful. The author's proposal differs in one way worth
keeping explicit: it passes the *picked* references, not the pools to pick from. To keep simulation
call sites short:

```rust
// Pure: shape only. No model, no context generic.
pub fn entry<R: RngExt>(rng: &mut R, opts: &Opts, owner_id: Uuid,
                        activity_id: Option<Uuid>, position: Option<Position>) -> Entry

// Model-aware: picks references, then calls the pure one.
pub fn entry_in_model<R: RngExt>(rng: &mut R, ctx: &SimulationContext) -> Entry
```

- **Simulation** keeps calling the model-aware layer, so `Action` generation and its gating are
  unchanged.
- **Round-trip tests** call the pure layer with fabricated references, so every field varies.
- **Shape logic** (the sequence/completion rule, temporal, naming) is written once, in the pure
  layer.
- The pure layer needs only `&Opts`, so the `C: GenerationContext` generic leaves it.
  `GenerationContext` has one implementor (`SimulationContext`), so by the same test it is a
  concrete abstraction too.

Names and signatures are illustrative. `Entry` is the natural first conversion: it has the coverage
gap and the most references.

## 7. How this meets the generation research

The agent's reading of the [generation research](./source-2026-12-08-generation-research.md), not
something that discussion concluded:

- The DST report's verdict is that all four systems keep the world model in a workload layer,
  "never in leaf generators". The two-layer split is that shape.
- The industry report's "require explicitly" pattern (Pact, Snaplet's connect) is the same move as
  passing references in, and its named regret is implicit dependency creation.
- The PBT report's least invasive option keeps the `Arbitrary` signature and gates at `Action`
  selection. That is compatible with the model-aware layer, but it leaves round-trip tests without
  a model-free generator.

## 8. Where it stands

Not decided.

- **Author's lean:** drop the traits and write functions.
- **Agent's suggested order:** delete `ArbitraryFromMaybe`; convert the six `ArbitraryFrom<T>`
  impls to functions (no generic use, closest to `ConvWith`); then `Entry`, then the rest of
  `Arbitrary`.
- **What would argue for keeping `Arbitrary`:** a real generic consumer, such as a generic
  round-trip helper, a hegel generator adapter, or blanket `Vec`/`Option` impls.

Open:

- Whether the pure layer stays RNG-driven or becomes hegel-native generators.
- Where the model-aware layer lives relative to a future workload layer.
- How this interacts with the validity questions in the generation research (who rolls `p_valid`,
  what replaces fabrication).
