# Patch Stack

Keep patches minimal, orthogonal, and upstreamable (`git format-patch` from a GitHub fork of `rust-lang/rust`).
Apply order is lexicographical (`0001-*.patch`, `0002-*.patch`, ...).

## Current Series

1. `0001-fix-needs-async-drop-sync-adt-pruning.patch`: skip sync `adt_drop_tys` query cache during async drop analysis (eliminates 50–77x coroutine/async-drop inflation on sync-only ADTs without causing `Box<Self>` query cycles).
2. `0002-fix-async-drop-stale-context.patch`: refresh saved `CTX_ARG` in `Operation::AsyncDrop` (fixes `&mut Context` stack-pointer UAF in `async_drop_in_place`).
3. `0003-fix-async-drop-in-place-double-drop.patch`: set coroutine discriminant to `RETURNED` after async drop completes (fixes double-drop of plain `Drop` locals and captured upvars).
4. `0004-fix-future-drop-poll-mir-ices.patch`: fix `FutureDropPoll` / `AsyncDropGlue` MIR ICEs in `elaborate_drop::drop_block`, `coroutine::drop` (`FixReturnPendingVisitor`, `POISONED` return type, `local_info`), `async_destructor_ctor`, and `inline::check_mir_is_available`.

All 4 patches apply cleanly with `patch -p1 --fuzz=0` both sequentially and independently against the pinned upstream baseline (ready for 4 separate upstream PRs).

## Planned Next

- Built-in `sync_drop_async_drop` lint: reject `#![feature(async_drop)]` coroutines / `AsyncDrop` values crossing synchronous `Drop` boundaries (`dyn Future`/`dyn Stream`, non-`async_drop` external crates, `mem::drop`, `Drop`-only wrappers).
- Fix `async_drop` §1 / §1b: sync `Drop` fallback for suspended coroutines and `async move` upvar async drop.

Drop each patch from this directory as soon as the corresponding upstream PR lands in the pinned nightly baseline.
