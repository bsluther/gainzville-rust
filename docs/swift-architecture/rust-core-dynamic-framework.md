# The Rust core ships as a dynamic framework

> Decision record, 2026-12-24. Written while fixing a crash in Xcode Previews
> (Xcode 27.3, macOS 27.0.1). How to run the build is in
> [`swift-app/SWIFT-APP.md`](../../swift-app/SWIFT-APP.md); this page is the why.

## Decision

The Swift app loads the Rust core (`gv-ffi`, with SQLite inside it) as a dynamic
framework, `GvFfi.framework`, embedded in the app bundle. It is no longer linked
into the app executable as a static library.

## What was there before

From the first Swift proof of concept until this change:

- `gv-ffi` declared `crate-type = ["cdylib", "staticlib"]`. The `cdylib` was only
  read by `uniffi-bindgen` to generate bindings. The `staticlib`,
  `libgv_ffi.a` (881 object files, about 63 MB per target), was what shipped.
- The scripts merged the two macOS archives with `lipo` and ran
  `xcodebuild -create-xcframework -library libgv_ffi.a -headers gv-ffi/bindings/`
  for each platform.
- Xcode's linker copied the Rust code into the `Gainzville` executable. The app
  was one binary and there was no Embed Frameworks build phase.
- The macOS target passed `-framework SystemConfiguration` to the linker, because
  a static archive doesn't record the system frameworks it needs and the `whoami`
  crate needs that one.

## What it is now

- `gv-ffi` declares `crate-type = ["cdylib"]`. Cargo links the Rust side itself
  into `libgv_ffi.dylib` for each target.
- `scripts/assemble-xcframework.sh` wraps each dylib as `GvFfi.framework` (an
  rpath-relative install name, an `Info.plist`, an ad hoc signature) and builds
  `swift-app/Frameworks/GvFfi.xcframework` from the three frameworks. Both
  rebuild scripts end by calling it.
- Each app target links the framework and copies it into the app in an Embed
  Frameworks phase, where Xcode signs it again. At launch `dyld` loads it.
- The dylib records its own system frameworks, so the macOS linker flag is gone.
- Unchanged: the generated `gv_ffi.swift`, the C header and module map in
  `swift-app/Frameworks/`, the bridging header, and `SWIFT_INCLUDE_PATHS`.

## Why

Xcode Previews crashed on every preview once previews started running Rust.
(Before `.gvPreview()` no preview executed Rust, so the problem was hidden.)
Launching the app normally was fine on the simulator, on a device and on macOS.

Previews don't launch the normally linked app. Xcode links the app's object
files, and any static archives, in memory inside the preview process with its
own JIT linker, and leaves dynamic libraries to `dyld`. As a static archive the
whole Rust core went through that JIT linker.

What the crash reports showed (`Gainzville-2026-12-23-23*.ips`, five identical):

- `EXC_BAD_ACCESS` / `SIGBUS`, `KERN_PROTECTION_FAILURE`, on the thread
  `sqlx-sqlite-worker-0`. The registers held the arguments of `sqlite3_open_v2`.
- The faulting address was inside a 1664 KB region with no permissions. That
  size is exactly the bundled `sqlite3.o`: 11 pages of other sections plus 93
  pages of code, 104 pages of 16 KB. The address was exactly the offset of
  `_sqlite3_open_v2` within it.
- So the JIT linker had reserved the address range for SQLite's object file and
  assigned its symbols addresses, but the code was never mapped there. The first
  call into SQLite jumped into empty memory.

With the core in a framework, none of it passes through the JIT linker. Previews
have worked since.

### What is not known

Why Xcode 27.3's JIT linker failed to map that one object. Its memory manager
is closed source, and nothing found in Apple's release notes, the forums or
LLVM's tracker describes this failure. The fix goes around the problem. It was
not confirmed that only `sqlite3.o` was affected; it is simply the first Rust-side
code the app calls.

One reading of the crash was ruled out: the jump was not a bad jump table. Every
JIT-linked function is reached through an indirect stub, so a crash with the
program counter equal to the stub register is what any call into unmapped code
looks like.

### Sources

- Lang Hames, "Powering Xcode Previews with LLVM's JIT", LLVM Developers'
  Meeting, October 2025:
  <https://llvm.org/devmtg/2025-10/slides/technical_talks/hames.pdf>. Object
  files and archives are JIT-linked eagerly, every function gets a stub, dynamic
  libraries stay with `dyld`, and the talk says some JIT bugs are still open.
- Apple, "Understanding build product layout changes in Xcode":
  <https://developer.apple.com/documentation/xcode/understanding-build-product-layout-changes>.
- Ferrostar issue 344, a uniffi static xcframework failing in previews with a
  different symptom (a JIT link error):
  <https://github.com/stadiamaps/ferrostar/issues/344>. Its workaround was
  Editor > Canvas > Use Legacy Previews Execution, which still exists in Xcode 27.
  We did not try it; it is a per-machine Xcode setting, not something the
  repository can carry.

## Costs

- The app is two binaries, and the framework has to be embedded and signed. A
  build that links the framework without embedding it starts and then fails to
  load it. The git-ignored xcframework on disk has to match the checkout: a
  dynamic xcframework with a pre-change checkout does exactly this.
- `dyld` loads one more library at launch. Not measurable for one library.
- The framework is assembled by a script of ours. No end-to-end example of a
  uniffi dynamic xcframework turned up to copy, so the bundle layout follows
  Apple's general rules for frameworks.

## Not yet tried

Uploading to TestFlight or the App Store. Store validation checks embedded
frameworks more strictly than a local run does (bundle keys, minimum OS,
signing), and the hand-written `Info.plist` in `assemble-xcframework.sh` is the
first place to look if an upload is rejected.

## Checked

On 2026-12-24: the app launches and runs on the simulator, a physical iPhone
and macOS. Every `#Preview` in the app renders (checked by hand).
`scripts/regen-bindings.sh` runs end to end; `rebuild-xcframework.sh` is the
same steps without the binding generation.

## Going back, or revisiting

Static linking has one real advantage, a single binary with no embedding step,
so it may be worth another look if a later Xcode fixes its JIT linker. To test
that: restore `staticlib` in `gv-ffi/Cargo.toml`, build the xcframework from the
`.a` files with `-library` and `-headers` as described above, remove the two
Embed Frameworks phases, restore `-framework SystemConfiguration` on the macOS
target, and open any preview that uses `.gvPreview()`. A crash at the first
SQLite call within a couple of seconds means nothing has changed.

## Related: previews run the app's `init`

Found during the same investigation. To render a preview Xcode runs
`GainzvilleApp.init`, which used to open `Documents/gainzville.sqlite`. The macOS
app has no sandbox, so that is the user's real database. `makeClient()` now
returns the preview fixture when `XCODE_RUNNING_FOR_PREVIEWS` is `1`.
