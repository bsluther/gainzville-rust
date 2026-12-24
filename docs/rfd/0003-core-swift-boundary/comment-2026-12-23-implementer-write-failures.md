# RFD 0003 comment: implementer, write failures

- Date: 2026-12-23
- Lens: what was built for the "Write failures (2026-11-04)" lean, and where it differs from it.
- Read: RFD 0003 at bca38fd; `core/src/error.rs`; `gv-ffi/src/types.rs`; `client/client.rs`; `GvKit/GvWrites.swift`; the attribute editors

## Verdict
The write-failures lean is built, in the commit that adds this comment. A failed write is shown to the user, and an editor no longer keeps displaying a value that wasn't saved. Two parts differ from the lean.

## Concerns
- Re: "A typed error across the FFI": `FfiError` has three cases, `Rejected`, `Database` and `InvariantViolation`, each carrying the message. `RejectReason` is not mirrored, because nothing branches on a reason yet.
- Re: "The GvKit write helpers throw": they don't. `run` reports each failure to `GvClient.failures`, and every helper returns whether its write committed. Throwing would make about 40 call sites handle an error the banner already covers, and needs a "mark handled" mechanism that has no user yet.
- Re: "One default toast path": built as a banner in `RootView`. A rejection dismisses itself after 6 s. A database or invariant failure stays until dismissed.
- Not in the lean: the editors. On blur, a failed write puts the stored value back. On the 1 s debounce the typed text stays.

## Missing
- Messages are core's developer wording, shown as is.
- A create under a missing parent came back as `Database`, not `Rejected`. Foreign keys are deferred, so the violation likely surfaces at commit, which `client.rs` maps with `db_err`, not `sql_err`. The user would see "Something went wrong" for a correct refusal.
- Failed queries (`$query.error`) are still silent.
- The library's default-value field still shows unsaved text after a failed write.
- Failures with no waiting caller stay deferred, as the RFD says. `GvFailures.report` is where they would land.

## Recommendation
Record this as built. Switch the helpers to throwing when the first form wants to show its own validation message; until then the returned result is enough.

## Can expand on
- How the failures were reproduced on sample data.
- Classifying commit-time constraint failures.
- User-facing wording for rejections.
