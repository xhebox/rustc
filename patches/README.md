# Patch Stack

Keep patches minimal, orthogonal, and upstreamable (`git format-patch` from a GitHub fork of `rust-lang/rust`).
Apply order is lexicographical (`0001-*.patch`, `0002-*.patch`, ...).

## Current Series

1. `0001-fix-needs-async-drop-sync-adt-pruning.patch`: skip sync `adt_drop_tys` query cache during async drop analysis (eliminates 50–77x coroutine/async-drop inflation on sync-only ADTs without causing `Box<Self>` query cycles).
2. `0002-fix-async-drop-stale-context.patch`: refresh saved `CTX_ARG` in `Operation::AsyncDrop` (fixes `&mut Context` stack-pointer UAF in `async_drop_in_place`).
3. `0003-fix-async-drop-in-place-double-drop.patch`: set coroutine discriminant to `RETURNED` after async drop completes (fixes double-drop of plain `Drop` locals and captured upvars).
4. `0004-fix-future-drop-poll-mir-ices.patch`: fix `FutureDropPoll` / `AsyncDropGlue` MIR ICEs in `elaborate_drop::drop_block`, `coroutine::drop` (`FixReturnPendingVisitor`, `POISONED` return type, `local_info`), `async_destructor_ctor`, and `inline::check_mir_is_available`.
5. `0005-fix-coroutine-layout-interval-packing.patch`: replace single-variant eligibility in `rustc_abi::layout::coroutine` with deterministic first-fit interval packing guided by `storage_conflicts` (restores overlap for sequential and `match`-arm `.await`s under `#![feature(async_drop)]`, and packs non-conflicting multi-variant locals).
6. `0006-transitive-async-drop-propagation.patch`: propagate `async_drop` transitively from non-`MacrosOnly` dependencies via `async_drop_enabled_in` in `rmeta` (skipping `staged_api` crates) and unlock `core::future::{AsyncDrop, async_drop_in_place}` automatically.
7. `0007-add-async-drop-safety-lints.patch`: add four independent default-`Deny` safety lints (`explicit_sync_drop_of_async_drop`, `implicit_sync_drop_of_async_drop`, `async_drop_unsized_to_sync_dyn`, `async_drop_passed_to_sync_api`) active whenever `async_drop_enabled_in(LOCAL_CRATE)` is enabled.
8. `0008-sync-coroutine-drop-fallback.patch`: generate a synchronous fallback `coroutine_drop` shim alongside `coroutine_drop_async` so synchronously dropping a suspended coroutine runs live locals' sync `Drop` instead of leaking, and prune pure-sync nested coroutines from `async_drop` elaboration.
9. `0009-fix-async-drop-poisoned-coroutine.patch`: treat `CoroutineArgs::POISONED` as a no-op `Poll::Ready(())` in `create_coroutine_drop_shim_async` (mirroring sync `create_coroutine_drop_shim`) so async-dropping an unwound coroutine after `catch_unwind` neither re-panics with `ResumedAfterPanic` nor hangs under `-Zasync-panic=no`.

All 9 patches apply cleanly with `patch -p1 --fuzz=0` in sequence against the pinned upstream baseline.

## Planned Next

- Fix `async_drop` §1b: `async move` captured upvars running `AsyncDrop` without manual rebinding.

Drop each patch from this directory as soon as the corresponding upstream PR lands in the pinned nightly baseline.
