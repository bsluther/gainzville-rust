# Source: generation research, 2026-12-08

Four reports from research agents, run in parallel on one problem statement. Each is reproduced as
delivered, with headings demoted and session-local paths shortened. The agents read shallow clones
of public repositories and used web search; nothing was built or run. Many documentation and paper
hosts were outside the session's network allowlist, and each report says which of its claims rest on
search snippets or memory. Treat counts and quotations as leads to check, not as verified facts.

## The problem statement given to each agent

A generator produces a value, but whether that value is valid depends on a world the value doesn't
contain. How should a generation system control, represent, and report validity that is relative to
external state?

1. **What does "valid" mean?** At least three levels: intrinsic (checkable from the value alone),
   relational (true against the world: a referenced row exists, the owner matches), behavioural (the
   system would accept the operation given all state and guards).
2. **Control, on the way in.** How is a generator told what to aim for (valid, or broken in a
   specific way) so that composed generators don't each roll their own dice?
3. **Reporting, on the way out.** Does generation return more than a value?
4. **Impossibility.** What happens when the world can't support a valid instance?
5. **Where is the boundary between generation and simulation?** Generating one value is sampling;
   generating an action repeatedly against mutating state is a simulation.

Also: "start from something valid and break exactly one thing" as an answer to 2 and 3.


---

## Report: DST systems

### 1. Verdict

All four systems put the world model in a stateful workload/simulator layer, never in leaf generators, and generate by reading that model. None lets leaves roll validity dice: validity is decided once per operation at the top, and the expected outcome is either produced alongside the request or recomputed by a model oracle. The disagreement is where the expectation comes from: TigerBeetle plans it before building, FoundationDB derives it from the generated arguments afterwards, and Turso asks its shadow model after execution. None names the intrinsic/relational/behavioural levels.

### 2. Per system

**TigerBeetle** (read: `src/state_machine/workload.zig`, `auditor.zig`, `src/vopr.zig`)
- Validity is behavioural and three-valued: `TransferOutcome { success, failure, unknown }`; `unknown` covers races and balance limits.
- Control: one `TransferPlan { valid, limit, method }` per transfer, from `transfer_index_to_plan` (a PRNG seeded by plan seed XOR index). Ids are a reversible permutation of the index, so intent is recoverable from the id.
- Reporting: `build_transfer` returns a `CreateTransferStatusSet` of allowed result codes. The Auditor stores it per in-flight request and panics on a reply outside the set.
- Invalid means valid plus one break: it still picks created accounts, and the `transfer_templates` table sets only `ledger` to 0 or 9, with a known code.
- Impossibility: `pick_account(...) orelse return null`, and the batch stops early ("Hopefully it will be unblocked"). An unavailable method is swapped, which may "narrow the TransferOutcome... but never broaden it". `build_request` forces an early `create_accounts`.

**FoundationDB** (read: `fdbserver/workloads/FuzzApiCorrectness.cpp`, `ApiCorrectness.cpp`, `documentation/sphinx/source/client-testing.rst`)
- No valid/invalid flag at generation. Arguments are drawn freely, then each test builds an `ExceptionContract` mapping error code to `Never | Possible | Always`, via `requiredIf(key >= getMaxKey)`, `possibleIf(...)`. `handleNotThrown` fails if an `Always` error is missing.
- `ApiCorrectness` keeps a `MemoryKeyValueStore` and compares results against it.
- The workload interface is `setup` ("populate the database"), `start`, `check`; setup handles dependency ordering.

**Turso** (read: `sql_generation/generation/mod.rs`, `testing/simulator/generation/{plan,property}.rs`, `model/property.rs`, `runner/execution.rs`, `testing/concurrent-simulator/workloads.rs`)
- Traits `Arbitrary`, `ArbitraryFrom<T>`, `ArbitraryFromMaybe` (returns `Option`) and a `backtrack` combinator. `GenerationContext` exposes only `tables()` and `opts()`.
- Intent is at property level: `Property::DoubleCreateFailure` and `DropSelect` are sequences built to end in an error, expanded into `Assumption`, queries, `Assertion`.
- Impossibility is handled by weights: `PropertyDiscriminants::weight` returns 0 when `ctx.tables().is_empty()`, and the first interaction is always a `Create`. The concurrent simulator's `Workload::generate` returns `Option<Operation>`; on `None` the next workload is tried.
- Reporting: the `Shadow` trait applies each query to the model. A constraint error the shadow would accept is a bug ("Turso rejected with constraint error but shadow would accept"), and so is the reverse.

**Antithesis** (read: the public `antithesishq/antithesis-skills` repo; docs only via search snippets)
- The test composer schedules user commands (`first_`, `parallel_driver_`, `serial_driver_`, `finally_`...). The workload owns any model.
- Its input-review skill lists "Inputs drawn exclusively from a narrow valid subset" as an anti-pattern and wants the valid/invalid mix as "a per-run parameter".
- `Sometimes` assertions are "reach claims" that the workload really hit the intended behaviour.

**Jepsen** (read: `jepsen-io/generator`, `src/jepsen/generator.clj`)
- Generators are "purely functional objects" with `op` returning `[op gen']` or `:pending`, and `update` reacting to completions. The context is passed in.

### 3. Generation/simulation boundary

There is a distinct workload layer everywhere. TigerBeetle: VOPR (cluster, faults, time) calls `workload.build_request` and `on_reply`; the Workload owns the Auditor. Turso: leaf generators in `sql_generation` are stateless, and `SimulatorEnv` owns the shadow tables and lends them out as context. Jepsen makes the generator a pure state machine. No one reads state from the system under test; the model is updated only from acknowledged results.

### 4. "Start valid and break it"

- Verified in TigerBeetle (above) and in Turso's failure properties.
- Antithesis: the closest source is the blog post "Why we taught agents to break distributed safety properties" (antithesis.com/blog/2026/mutation-testing/). I could not read it. Its companion skill says: "inject one realistic bug designed to break exactly that property". That breaks the system to validate the oracle, not inputs. I found no Antithesis source describing break-one-thing input generation, and cannot confirm this is the post the owner remembers.

### 5. What transfers (my judgement)

- Cheapest: make generation fallible (`Option`, as in `ArbitraryFromMaybe`), give each action kind a weight that is zero when the model can't support it, and seed the world first. Delete silent fabrication. Let the model predict accept/reject, as Turso does.
- Most principled: TigerBeetle's shape. Roll `p_valid` once per action into a plan (valid, or one named break); leaves receive the plan and never roll. Return the action plus the allowed set of outcomes, with an explicit `unknown`, and have the loop assert membership.
- Add coverage counters per break kind, as a local stand-in for `Sometimes`.

### 6. Not checked

- antithesis.com, dropbox.tech and cljdoc.org are outside the network allowlist. Antithesis docs and blog claims rest on search snippets; only the skills repo was read.
- FoundationDB's `TestWorkload` header and talks were not read; the phases come from the client-testing doc.
- Not covered: Dropbox, Resonate, S2, sled, WarpStream, madsim; TigerBeetle `src/testing/` beyond a grep.

Clones are under `<scratchpad>/` (`tigerbeetle`, `turso`, and `research-dst/{fdb,ant-skills,jepsen-gen}`).


---

## Report: PBT frameworks

### 1. Verdict

Every stateful PBT framework I read answers state-dependent validity the same way: applicability is decided once, at the command-selection layer, from the model. Leaf generators are never asked to cope with a world that cannot supply them. None returns validity metadata from generators, and none fabricates; an impossible command is simply not offered, or the step is rejected. They differ in where the gate sits: before selection, after generation, or inside the rule body. They also differ in whether references are symbolic variables or live values.

### 2. Comparison

Read from cloned source or the local registry, except where section 6 says otherwise.

| Framework | Told what is applicable | Reference to an existing thing | Impossible case |
|---|---|---|---|
| Hypothesis | `@precondition`, checked before rule selection | `Bundle`, `consumes` | A rule with an empty bundle is not selectable; no valid rule at all raises `InvalidDefinition` |
| Hegel 0.15.2 | Only `tc.assume` inside a `#[rule]`; there is no precondition attribute | `Variables::draw` / `consume` | An empty pool calls `assume(false)`; `stateful::run` skips that step, not the test case |
| proptest-state-machine | `transitions(&State)` returns a strategy | `sample::select` over the state | `preconditions` relies on global rejection (limit 1024); `select` on an empty collection fails obscurely |
| PropEr `statem` | `command(SymbolicState)` | Symbolic vars `{var,N}` | Retries, then a `cant_generate` error at `constraint_tries` |
| Hedgehog | `commandGen :: state Symbolic -> Maybe (gen input)` | `Var` in `Symbolic` / `Concrete` forms | `Nothing` means not applicable now |
| quickcheck-state-machine | `generator :: model Symbolic -> Maybe (Gen cmd)` | Symbolic references | `Nothing` |
| `arbitrary` crate | Not stateful | None | Every `arbitrary` returns `Result`; `choose` on empty returns `Err` |

- **Validity levels (Q1):** no framework names the three levels. The line they draw in practice is intrinsic validity in generators, relational validity in precondition or `Require`, and behavioural validity in postcondition, `Ensure` or the model comparison.
- **Control (Q2):** nothing passes a "validity target" down through composed generators. Composition is `flatmap`, `prop_flat_map`, or imperative draws (`composite`, `data()`, Hegel's `tc.draw`).
- **Reporting (Q3):** always out-of-band on the test, never in the return type.
  - QuickCheck has `label`, `classify`, `tabulate`, and `cover` with `checkCoverage`.
  - Hypothesis has `event` and `target`.
  - Hegel has `note` and `target` only; I found no `event` equivalent.
- **Filtering (Q4):**
  - Hegel's `.filter` retries three times, then calls `assume(false)`.
  - Hypothesis and Hegel both have a `filter_too_much` health check.
  - QuickCheck's `maxDiscardRatio` defaults to 10.
  - Hypothesis's docs say to prefer construction, then `.filter`, then `assume`.
- **Why preconditions exist:** Hedgehog's docs say `Require` is "mainly used during shrinking", and the proptest book says the same. Both shrink a command list as data, so removing a step can orphan a later reference.

### 3. Generation versus simulation

- **Split designs** (proptest, PropEr, Hedgehog, quickcheck-state-machine): the generator is a stateless function from model state to a command. The framework owns the loop, and the model is advanced by a pure `apply` / `next_state` / `Update`. The whole sequence is generated before the real system runs.
- **Interleaved designs** (Hypothesis, Hegel): the rule body draws, executes and updates the model in one go. The user's struct owns the model, and the framework owns only rule choice and step count (Hegel caps at 50 steps).

The project's `Arbitrary(rng, &context)` plus an external loop is already the split shape. That confirms Decision 3 in `docs/generation-architecture.md`.

### 4. Deliberately invalid inputs

- None of the frameworks has a `p_valid` knob.
- The only first-class support I found is quickcheck-dynamic's `validFailingAction`. An action whose precondition fails but which "can meaningfully run" is executed as a negative action, expected to fail and to leave the model unchanged.
- The Hegel skill recommends separate accept and reject properties, with near-valid inputs for the reject side.
- "Start valid and break one thing" is not a framework feature anywhere I read. It is a user-written map over a valid generator, paired with a label.

### 5. What transfers (my judgement)

Yes, the pattern can replace silent fabrication, and the gating table in Decision 2 is most of it already.

- **Least invasive version:** keep the `Arbitrary` signature. Make "the model can supply this" a precondition owned by `Action` selection, in the Hedgehog shape: each variant is offered only when applicable. Leaf generators may then assume their sources exist; a miss becomes a bug (debug assert), not a fabrication.
- **Invalid inputs:** use a separate, explicit generator that takes a valid action and applies one named break, returning the action plus a small tag. Only the negative test pays for the tag. `p_valid` then lives in the loop as one coin flip at the root, which removes the leaf-or-root problem.
- **Hegel bridge:** one rule (or a plain loop) calls `Action::arbitrary` with `tc.draw(randoms())`. Because generation is re-run against the live model on replay, shrinking cannot orphan references. This is inferred, not tested.
- **Reporting:** label action variants and accept/reject outcomes with counters in the loop, plus `tc.note`.

Against the two project docs:

- `docs/hegel-pbt-integration-research.md` mentions "`#[rule]`/preconditions". Hegel 0.15.2 has no precondition attribute, only `#[rule]` and `#[invariant]`.
- Its description of `Variables` still holds in 0.15.2.
- Turso's `Option<Operation>`, cited in the architecture doc, is the same shape as Hedgehog's `commandGen`.

### 6. Not checked

- **Blocked hosts:** hypothesis.readthedocs.io, docs.rs, proper-testing.github.io and hackage-content.haskell.org are outside the network allowlist. I read the cloned repositories instead.
- **MacIver:** I only skimmed two articles in the Hypothesis repo (`generating-the-right-data`, `integrated-shrinking`). Nothing from his personal blog was read.
- **From memory:** Erlang QuickCheck (commercial), Bolero, and the swarm-testing reading of Hypothesis's rule feature flags.
- **Not run:** nothing was built or executed, and the Hegel shrinking claim in section 5 is untested.

Clones are under `<scratchpad>/research-pbt/`. Hegel source is at `~/.cargo/registry/src/*/hegeltest-0.15.2/src/stateful.rs`. No project files were modified.


---

## Report: CS literature

**Source status.** Most paper hosts were blocked (arxiv.org, cis.upenn.edu, cs.tufts.edu, ceur-ws.org, cefns.nau.edu, corpora.tika.apache.org, proper-testing.github.io); only github.com was fetchable. [F] = read at source, [S] = confirmed from search snippets or abstracts only, [M] = from memory, not verified.

### 1. Verdict
The literature agrees that generate-and-filter fails for sparse preconditions: it wastes tests and silently skews the distribution towards small, trivial cases. The standard remedy is constructive generation from the state the validity depends on, plus measuring what you actually generated. Stateful testing puts validity (preconditions) and expected outcome (postconditions) in an explicit model, not in the generator. Nobody recommends silently fabricating values; systems that tolerate invalid inputs declare the expected errors.

### 2. Vocabulary
- Intrinsic validity: "syntactic validity", "well-formedness".
- Relational validity: "semantic validity" (fuzzing), "precondition", "constrained generation".
- Behavioural validity: "precondition/postcondition against a model state"; "conformance".
- Control: "valid by construction", "generator combinators", "test selection criteria", "swarm configuration".
- Reporting: "test oracle" (specified, derived, implicit, partial), "expected errors", "labelling/classification".
- Impossibility: "discard"/"give up", "sparse precondition".
- Break-one-thing: "negative testing", "robustness testing", "input masking", "base choice", "[error]/[single]" annotations.
- Simulation: "stateful/state-machine PBT", "symbolic commands", "online (on-the-fly) vs offline MBT".

There is no single established three-level taxonomy; the syntactic/semantic split is the closest. This is my synthesis.

### 3. Findings
- **Meaning of valid.** Zest (Padhye et al., ISSTA 2019) separates a syntactic stage from a semantic stage; inputs can die in either [S]. Empirical: 1.03x–2.81x the branch coverage of baselines in the semantic stage on five Java benchmarks [S].
- **Control.**
  - QuickCheck (Claessen & Hughes, ICFP 2000): conditional properties discard failing cases, skew the distribution, and the fix is custom generators plus `classify`/`collect` [S, via lecture notes and later papers; the paper's own wording was not read].
  - Luck (POPL 2017), QuickChick derivation (POPL 2018), and Claessen–Duregård–Pałka (JFP 2015) derive generators from predicates. These are proposals with small evaluations; the last admits hand-written generators are faster [S].
  - Swarm testing (Groce et al., ISSTA 2012): randomly omit features per run. Empirical: 42% more distinct crashes in a week of testing [S].
  - CsmithEdge (Even-Mendoza et al., 2022): relaxing Csmith's strict validity-by-construction found seven miscompilation bugs Csmith missed [S]. This is evidence that pure always-valid generation loses bugs.
- **Reporting.**
  - Barr et al., "The Oracle Problem in Software Testing" (TSE 2015), gives the oracle taxonomy [S].
  - In state-machine PBT the generator returns only the command; the model computes the expected result [F, PropEr source docs].
  - SQLancer generates statements that may be semantically invalid (e.g. duplicate into a UNIQUE column) and attaches a declared `ExpectedErrors` list; syntax errors are never acceptable [F, SQLancer README].
  - Its PQS oracle builds a query guaranteed to fetch a chosen pivot row, so the generator knows the answer by construction [S].
- **Impossibility.** Preconditions in state-machine PBT exclude a command from being chosen in that state, which is ordering rather than rejection [F]. I found no work that formalises "the world cannot support this".
- **Generation vs simulation.** Stateful PBT treats them as two phases over one model: side-effect-free generation of a symbolic command sequence, then execution. `next_state` runs in both, and preconditions are re-checked during shrinking [F]. MBT names the alternative "online" testing, where generation and execution are interleaved [S]. Your loop is online; PropEr and Quviq are offline.
- **Practice.** Goldstein et al. (ICSE 2024; 30 interviews at Jane Street) find that writing generators and evaluating their effectiveness are the main pain points [S].

### 4. Start valid, break one thing
- Supported: Cohen et al. suggest only one error value per test case; Ammann & Offutt (1994) recommend a single invalid value so faults are less likely to be masked; Grindal et al. (2006) observed masking with multiple invalid values and found base choice reduces it [S].
- Category-partition (Ostrand & Balcer, CACM 1988) has `[error]` annotations for this [S].
- A robustness study found most OS-API failures came from single invalid values, though combinations also trigger some [S].
- In PBT, negative testing means dropping a precondition and adding a postcondition for the error [S, "Software Testing with QuickCheck"; attribution to Hughes, CEFP 2009, is by title match].

### 5. Reading list
1. Hughes, "Experiences with QuickCheck" (2016): the stateful model pattern; easy, about 30 pages.
2. Claessen & Hughes, QuickCheck (2000), conditional-property and distribution sections: short.
3. SQLancer README and the PQS paper: state-dependent generation with expected errors; easy.
4. Groce et al., "Swarm Testing" (2012): one simple idea; 11 pages.
5. Goldstein et al., "Property-Based Testing in Practice" (2024): what actually hurts; easy.
6. Padhye et al., "Semantic Fuzzing with Zest" (2019): vocabulary; skim.

### 6. Transfer (my judgement)
- Adopt:
  - Preconditions on the model, used to choose actions.
  - Intent as explicit input (valid, or invalid with a named single fault), with the expected outcome returned and checked.
  - "Cannot generate" as an explicit result, never fabrication.
  - Counts of valid, invalid-by-kind, and skipped per run.
  - Swarm-style per-run configuration, including validity probability.
- Skip: derived generators (Luck, QuickChick), reflective/free generators, coverage-guided or targeted PBT, uniform sampling.

### 7. Not verified
- Exact wording of the QuickCheck 2000 paper and of the Grindal survey.
- The ICSE 2024 paper's specific statements on preconditions.
- Whether Hughes 2016 discusses negative testing.
- Etna's findings, the Dropbox and AUTOSAR details, and Targeted PBT and FuzzChick beyond their abstracts.
- Hypothesis "Bundles" as prior art for reference-from-state generation [M].


---

## Report: Industry practice

Tags: [V] read in cloned source/docs this session; [S] search snippet or secondary summary only; [M] memory, not verified; [J] my judgement.

### 1. Verdict
Mainstream practice has converged on "valid by default, deviate by name": a builder yields an acceptable object with its dependencies satisfied, and the caller overrides only what the test is about. Validity against the world is not treated as a property of the value: the world (database, server response) decides, and generators steer towards or away from it. Nobody mainstream silently fabricates; they create the dependency, take it explicitly, or let the world reject it and count the rejection. The best-known regret is implicit dependency creation: slow suites from "factory cascades" and hidden coupling ("mystery guests").

### 2. Vocabulary
- Intrinsic: "validation", schema/format validation, parsing, value-object validity. Checked at the boundary with no I/O. Ecto: validations "can be executed without a need to interact with the database" [V].
- Relational: referential integrity, existence, uniqueness, "constraints". Checked by the database. Ecto: constraints "rely on the database and are always safe"; `unsafe_validate_unique` exists only "to provide quick feedback" and "has race conditions" [V].
- Behavioural: business rules, invariants, preconditions (Pact's "provider states", Cucumber's `Given`) [V]. Checked in the service/domain layer. DDD's aggregate-invariant term [M].
- "Parse, don't validate": parsing keeps what a check learned in the type [S]. It covers intrinsic validity only [J].

### 3. Findings
**Control**
- factory_bot: build strategies (`build`, `create`, `attributes_for`, `build_stubbed`), per-call overrides, traits; associations use the parent's strategy [V]. factory_boy propagates strategy to subfactories [V]. Laravel: states, `for`/`has` [V]. factori (Rust): `default` plus `mixin` plus overrides [V]. `fake` only derives intrinsic dummies [V].
- No surveyed factory library has a validity probability. Invalidity is always a named trait/state or explicit override.

**Reporting**
- Factories return only the object; related records are reached by navigating it. ex_machina warns a built association "does not have data that is only accessible after being inserted" [V].
- `FactoryBot.lint` builds every factory and fails on invalid ones: the builders themselves are checked [V].
- Schemathesis attaches metadata to each negative case ("Invalid component: Missing `Accept-Language` at header") and warns when operations mostly returned 404 (`missing_test_data`) [V].
- Regret: tests depending on data they didn't visibly create (mystery guest) [S].

**Impossibility**
- Create implicitly: factory_bot, factory_boy `SubFactory`, Laravel `'user_id' => User::factory()` [V]. Cost: cascades. TestProf's FactoryDefault fixes them "by reusing associated records" [V]; Laravel `recycle` does the same and picks randomly from a supplied collection [V]; factory_boy `django_get_or_create` [V].
- Require explicitly: Pact (each interaction "verified in isolation"; state injected by name) [V]; Snaplet's "connect" means "references to existing data rather than creating new data" [V]; fishery calls associations "often not required" [V].
- Ordering: Snaplet topologically sorts models and defers nullable parent ids [V]; Synth errors on cycles [V]; Rails fixtures hash labels into ids and disable referential integrity while loading, needing ordered fixtures for trees [V]; Django uses natural-key `dependencies` and deferred fields [V].

**Generation versus simulation**
No named standard layering found. De facto: fixtures/seeds (static world), factories (one object plus dependencies), provider states (named world), stateful generators (operations against an evolving world). Schemathesis lists Stateful as a separate phase reusing the same value generators [V].

### 4. Start valid, break one thing
- Builder defaults plus one override: Pryce, "safe values" [S].
- Traits/states/mixins [V].
- Myers: cover "one, and only one" uncovered invalid class per test [S]. The "not masked" wording attributed to ISTQB appears only in a study guide [S].
- Base choice coverage: hold all but one characteristic at base [S].
- Schemathesis: "exactly one mutation"; "break one leaf at a time" (source comments) [V].
- Chaos: steady-state hypothesis with control and experimental groups [V]. "One variable at a time" is not in the Principles text [V]; blast radius [S].
- Reason given throughout: attribution; a second fault hides the first.

### 5. Schemathesis
- Mode dial: `positive`, `negative`, `all` (default) [V]. Negative data comes from mutating the schema.
- Checks are split by mode: `negative_data_rejection`, `positive_data_acceptance`. The latter's accepted statuses include 404 and 409, "missing resources, conflicts": schema-valid is explicitly not world-valid [V].
- World: a pool of ids from 2xx responses; deletes mark ids gone; producers ordered before consumers [V].
- Links are applied "with some probability", so chains also test ids that don't exist. Default 0.85, calibrated per link from outcomes, floor 0.05 [V].
- Reports: failed check, invalid component, curl reproduction, replay id, shrunk case [V].

### 6. What transfers [J]
- Transfers: separate dials. An intrinsic mode (valid, or one named mutation) and a relational policy (draw from the model with probability p, else a nonexistent reference). A single `p_valid` conflates them.
- Transfers: return what was broken with the value, so the oracle expects the right rejection.
- Transfers: replace silent fabrication with "cannot generate, pick another action", plus a counter like `missing_test_data`. Producer-before-consumer ordering does the rest.
- Transfers: draw existing parents from the model (`recycle`) rather than creating new ones.
- Doesn't transfer: implicit creation inside an `Arbitrary` given a read-only context, and learning constraints from error messages. Schemathesis is black-box; this project has an in-memory model that can predict acceptance.

### 7. Not checked
- Network blocked: schemathesis.readthedocs.io, natpryce.com, martinfowler.com, thoughtbot.com, lexi-lambda.github.io, istqb.org, en.wikipedia.org, cs.purdue.edu. Pryce, Fowler, mystery guest, King, Myers, ISTQB and Ammann/Offutt rest on search snippets. Myers' rationale and the official ISTQB wording are unconfirmed.
- Not examined: Postman/Newman, Tonic, Neon/Supabase guides, pg_dump subsetters, protobuf fuzzers, Go libraries, DHH on fixtures.
- Schemathesis findings are from the repo HEAD (2026-12-08), not a tagged release.

Clones are under <scratchpad>/research-industry/ (laravel/docs landed in `docs/`). Most useful files there:
- schemathesis/docs/explanations/stateful.md, data-generation.md, adaptive-testing.md
- schemathesis/src/schemathesis/engine/link_calibration.py
- ecto/lib/ecto/changeset.ex
- docs.pact.io/website/docs/getting_started/provider_states.md
- test-prof/docs/recipes/factory_default.md
