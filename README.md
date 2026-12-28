# rustc

Personal patched nightly `rustc` build harness.

This repository does not mirror `rust-lang/rust` git history. It pins an upstream nightly source tarball in `upstream.env`, applies the patches under `patches/`, and builds prebuilt toolchains via GitHub Actions.

## Layout

- `upstream.env` — pinned upstream nightly source tarball URL and SHA-256.
- `patches/` — minimal patches applied on top of upstream (see `patches/README.md`).
- `bootstrap.toml` — `x.py` dist configuration (`llvm.download-ci-llvm = true`).
- `scripts/fetch-and-patch.sh` — downloads, verifies, unpacks, and patches the upstream source tree.
- `scripts/build-dist.sh` — builds stage2 `rustc`, `rust-std`, `cargo`, `clippy`, `rustfmt`, and `llvm-tools`, then bundles them into a `rustup`-linkable tarball.
- `scripts/install.sh` — downloads a release tarball and links it via `rustup toolchain link`.
- `.github/runner/Containerfile` & `.github/workflows/release.yml` — runner image and CI workflow (`x86_64-unknown-linux-musl` host + cross targets).

## Build & Release

Tag `nightly-<YYYY-MM-DD>-p<N>` or trigger `Release Toolchain` manually (`workflow_dispatch`).

Local build:

```bash
HOST=x86_64-unknown-linux-musl \
TARGETS=x86_64-unknown-linux-musl,aarch64-linux-android,x86_64-unknown-none \
./scripts/build-dist.sh
```

Install a release:

```bash
./scripts/install.sh xhebox/rustc <tag> [toolchain-name]
```
