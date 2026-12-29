#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/dist}"

# shellcheck source=../upstream.env
source "$ROOT_DIR/upstream.env"

HOST="${HOST:-x86_64-unknown-linux-musl}"
TARGETS="${TARGETS:-$HOST}"
RELEASE_TAG="${RELEASE_TAG:-nightly-${NIGHTLY_DATE}}"

SRC_DIR="$WORK_DIR/src"
if [[ ! -f "$SRC_DIR/x.py" ]]; then
  "$ROOT_DIR/scripts/fetch-and-patch.sh" "$WORK_DIR"
fi

IFS=',' read -r -a TARGET_LIST <<< "$TARGETS"

# Generate bootstrap.toml with host/target pins and cross-toolchain configs.
python3 - "$ROOT_DIR/bootstrap.toml" "$SRC_DIR/bootstrap.toml" "$WORK_DIR" "$HOST" "$TARGETS" <<'PY'
import os
import re
import shlex
import shutil
import subprocess
import sys

base_path, out_path, work_dir, host, targets_csv = sys.argv[1:6]
targets = [t.strip() for t in targets_csv.split(",") if t.strip()]
target_toml = ", ".join(f'"{t}"' for t in targets)

android_ndk = os.environ.get("ANDROID_NDK_HOME", "").strip()
rustc_sysroot = subprocess.run(
    ["rustc", "--print", "sysroot"],
    check=True,
    capture_output=True,
    text=True,
).stdout.strip()

lines = open(base_path, "r", encoding="utf-8").read().splitlines()
out = []
injected = False
for line in lines:
    out.append(line)
    if line.strip() == "[build]" and not injected:
        out.append(f'build = "{host}"')
        out.append(f'host = ["{host}"]')
        out.append(f"target = [{target_toml}]")
        if android_ndk and any("android" in t for t in targets):
            out.append(f'android-ndk = "{android_ndk}"')
        injected = True


def q(val: str) -> str:
    return '"' + val.replace("\\", "\\\\").replace('"', '\\"') + '"'


def cargo_portable_env(triple: str) -> dict[str, str]:
    env = os.environ.copy()
    env["CARGO_TARGET_DIR"] = os.path.join(work_dir, "cp-wrappers")
    res = subprocess.run(
        ["cargo", "portable", "env", "--target", triple, "--shell", "sh"],
        env=env,
        check=True,
        capture_output=True,
        text=True,
    )
    exports: dict[str, str] = {}
    for raw in res.stdout.splitlines():
        m = re.match(r"^export\s+([A-Za-z0-9_]+)=(.*)$", raw.strip())
        if not m:
            continue
        key, rhs = m.group(1), m.group(2)
        try:
            parts = shlex.split(rhs)
            val = parts[0] if parts else ""
        except ValueError:
            val = rhs.strip("'\"")
        exports[key] = val
    return exports


def emit_target_table(triple: str, kv: dict[str, str | bool]) -> None:
    if not kv:
        return
    out.append("")
    out.append(f"[target.{triple}]")
    for k, v in kv.items():
        if isinstance(v, bool):
            out.append(f"{k} = {'true' if v else 'false'}")
        else:
            out.append(f"{k} = {q(v)}")


def apply_cargo_portable(triple: str, kv: dict[str, str | bool]) -> None:
    env = cargo_portable_env(triple)
    slug = triple.replace("-", "_")
    upper = slug.upper()
    for field, env_key in (
        ("cc", f"CC_{slug}"),
        ("cxx", f"CXX_{slug}"),
        ("ar", f"AR_{slug}"),
        ("ranlib", f"RANLIB_{slug}"),
        ("linker", f"CARGO_TARGET_{upper}_LINKER"),
    ):
        if env.get(env_key):
            kv[field] = env[env_key]


def musl_libdir_for(triple: str) -> str:
    candidates = []
    if triple == "x86_64-unknown-linux-musl":
        candidates.extend(["/opt/musl-sysroot/usr/lib", "/usr/lib/x86_64-linux-musl"])
    candidates.append(
        os.path.join(rustc_sysroot, "lib", "rustlib", triple, "lib", "self-contained")
    )
    for d in candidates:
        if os.path.isfile(os.path.join(d, "libc.a")):
            return d
    raise RuntimeError(f"could not find libc.a for {triple} in {candidates}")


all_triples = []
for t in [host, *targets]:
    if t not in all_triples:
        all_triples.append(t)

for triple in all_triples:
    kv: dict[str, str | bool] = {}

    if triple == "x86_64-unknown-linux-musl" and os.path.isfile("/opt/musl-sysroot/usr/lib/libc.a"):
        if triple == host:
            kv["crt-static"] = False
        wrapper_dir = os.path.join(work_dir, "musl-wrappers")
        os.makedirs(wrapper_dir, exist_ok=True)
        common_flags = (
            "--target=x86_64-alpine-linux-musl "
            "--gcc-triple=x86_64-alpine-linux-musl "
            "--sysroot=/opt/musl-sysroot "
            "--gcc-toolchain=/opt/musl-sysroot/usr "
            "--rtlib=libgcc --unwindlib=libgcc -stdlib=libstdc++ "
            "-fuse-ld=lld -Qunused-arguments"
        )
        cc_wrapper = os.path.join(wrapper_dir, "x86_64-linux-musl-clang")
        cxx_wrapper = os.path.join(wrapper_dir, "x86_64-linux-musl-clang++")
        with open(cc_wrapper, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\nexec clang {common_flags} "$@"\n')
        with open(cxx_wrapper, "w", encoding="utf-8") as f:
            f.write(
                f'#!/bin/sh\nexec clang++ {common_flags} -Wno-unknown-warning-option "$@"\n'
            )
        os.chmod(cc_wrapper, 0o755)
        os.chmod(cxx_wrapper, 0o755)
        kv["musl-libdir"] = "/opt/musl-sysroot/usr/lib"
        kv["cc"] = cc_wrapper
        kv["cxx"] = cxx_wrapper
        kv["ar"] = shutil.which("llvm-ar") or "llvm-ar"
        kv["ranlib"] = shutil.which("llvm-ranlib") or "llvm-ranlib"
        kv["linker"] = cc_wrapper

    elif triple in ("x86_64-unknown-linux-musl", "aarch64-unknown-linux-musl"):
        if triple == host:
            kv["crt-static"] = False
        kv["musl-libdir"] = musl_libdir_for(triple)
        apply_cargo_portable(triple, kv)

    elif triple == "aarch64-linux-android" and android_ndk:
        bindir = os.path.join(android_ndk, "toolchains", "llvm", "prebuilt", "linux-x86_64", "bin")
        kv["cc"] = os.path.join(bindir, "aarch64-linux-android21-clang")
        kv["cxx"] = os.path.join(bindir, "aarch64-linux-android21-clang++")
        kv["ar"] = os.path.join(bindir, "llvm-ar")
        kv["ranlib"] = os.path.join(bindir, "llvm-ranlib")
        kv["linker"] = os.path.join(bindir, "aarch64-linux-android21-clang")

    elif triple == "x86_64-unknown-linux-gnu" and triple == host:
        wrapper_dir = os.path.join(work_dir, "gnu-wrappers")
        os.makedirs(wrapper_dir, exist_ok=True)
        cc_wrapper = os.path.join(wrapper_dir, "x86_64-linux-gnu-clang")
        cxx_wrapper = os.path.join(wrapper_dir, "x86_64-linux-gnu-clang++")
        with open(cc_wrapper, "w", encoding="utf-8") as f:
            f.write('#!/bin/sh\nexec clang -fuse-ld=lld -Qunused-arguments "$@"\n')
        with open(cxx_wrapper, "w", encoding="utf-8") as f:
            f.write(
                '#!/bin/sh\nexec clang++ -fuse-ld=lld -Qunused-arguments -Wno-unknown-warning-option "$@"\n'
            )
        os.chmod(cc_wrapper, 0o755)
        os.chmod(cxx_wrapper, 0o755)
        kv["cc"] = cc_wrapper
        kv["cxx"] = cxx_wrapper
        kv["ar"] = shutil.which("llvm-ar") or "llvm-ar"
        kv["ranlib"] = shutil.which("llvm-ranlib") or "llvm-ranlib"
        kv["linker"] = cc_wrapper

    elif triple in ("x86_64-unknown-linux-gnu", "aarch64-apple-darwin", "x86_64-pc-windows-msvc"):
        apply_cargo_portable(triple, kv)

    emit_target_table(triple, kv)

open(out_path, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY

pushd "$SRC_DIR" >/dev/null
env -u CI python3 x.py dist --stage 2 \
  rustc \
  rust-std \
  cargo \
  clippy \
  rustfmt \
  llvm-tools

if [[ "${RUN_TESTS:-1}" != "0" ]]; then
  echo "Running release verification tests (stage 2, host=$HOST) ..."
  env -u CI python3 x.py test --stage 2 --target "$HOST" \
    tests/ui/async-await \
    tests/ui/coroutine \
    tests/ui/drop \
    compiler/rustc_abi \
    --skip tests/ui/sanitizer
fi
popd >/dev/null

STAGE_DIR="$WORK_DIR/bundle-${HOST}"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$OUT_DIR"

DIST_DIR="$SRC_DIR/build/dist"
install_pkg() {
  local tarball="$1"
  local tmp="$WORK_DIR/unpack"
  rm -rf "$tmp"
  mkdir -p "$tmp"
  tar -xf "$tarball" --strip-components=1 -C "$tmp"
  "$tmp/install.sh" --prefix="$STAGE_DIR" --disable-ldconfig
}

for comp in rustc cargo clippy rustfmt llvm-tools; do
  tb=$(find "$DIST_DIR" -maxdepth 1 \( -name "${comp}-nightly-${HOST}.tar.xz" -o -name "${comp}-preview-nightly-${HOST}.tar.xz" \) | head -n 1)
  if [[ -n "$tb" ]]; then
    echo "Installing $(basename "$tb") ..."
    install_pkg "$tb"
  fi
done

for tgt in "${TARGET_LIST[@]}"; do
  tb=$(find "$DIST_DIR" -maxdepth 1 -name "rust-std-nightly-${tgt}.tar.xz" | head -n 1)
  if [[ -n "$tb" ]]; then
    echo "Installing $(basename "$tb") ..."
    install_pkg "$tb"
  fi
done

# Drop rust-installer metadata files so the directory can be linked directly by rustup.
rm -rf "$STAGE_DIR/lib/rustlib/components" \
       "$STAGE_DIR/lib/rustlib/manifest-"* \
       "$STAGE_DIR/lib/rustlib/rust-installer-version" \
       "$STAGE_DIR/lib/rustlib/uninstall.sh" \
       "$STAGE_DIR/lib/rustlib/install.log"

# Upstream musl rust-lld is built without zlib, while Alpine's musl-dev objects
# ship zlib-compressed .debug_* sections. Decompress self-contained Linux ELF
# objects/archives before bundling so rust-lld can link them out of the box.
OBJCOPY=$(command -v llvm-objcopy || command -v objcopy)
READELF=$(command -v llvm-readelf || command -v readelf)
shopt -s nullglob
for sc_obj in "$STAGE_DIR"/lib/rustlib/*-linux-*/lib/self-contained/*.o \
              "$STAGE_DIR"/lib/rustlib/*-linux-*/lib/self-contained/*.a; do
  "$OBJCOPY" --decompress-debug-sections "$sc_obj"
  if "$READELF" -t "$sc_obj" 2>/dev/null | grep -q "COMPRESSED"; then
    echo "error: compressed ELF section remains in $sc_obj" >&2
    exit 1
  fi
done
shopt -u nullglob

# Verify essential host binaries are present before bundling.
for bin_name in rustc rustdoc cargo clippy-driver rustfmt; do
  if [[ ! -x "$STAGE_DIR/bin/$bin_name" ]]; then
    echo "error: missing expected binary $STAGE_DIR/bin/$bin_name" >&2
    exit 1
  fi
done

ARCHIVE_NAME="rustc-${RELEASE_TAG}-${HOST}.tar.xz"
tar -C "$STAGE_DIR" -cJf "$OUT_DIR/$ARCHIVE_NAME" .
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$OUT_DIR" && sha256sum "$ARCHIVE_NAME" > "${ARCHIVE_NAME}.sha256")
else
  (cd "$OUT_DIR" && shasum -a 256 "$ARCHIVE_NAME" > "${ARCHIVE_NAME}.sha256")
fi

echo "Built $OUT_DIR/$ARCHIVE_NAME"
