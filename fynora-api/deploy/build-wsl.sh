#!/usr/bin/env bash
set -euo pipefail

target="${1:-x86_64-unknown-linux-musl}"
api_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export PATH="$HOME/.cargo/bin:$PATH"

if ! command -v cargo >/dev/null 2>&1; then
  echo "cargo not found in this WSL distro." >&2
  echo "Install Rust: curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal" >&2
  exit 1
fi

if ! rustup target list --installed | grep -qx "$target"; then
  rustup target add "$target"
fi

rustflags="${RUSTFLAGS:-}"
if [[ "$target" == *-musl ]]; then
  if command -v musl-gcc >/dev/null 2>&1; then
    export CC_x86_64_unknown_linux_musl="${CC_x86_64_unknown_linux_musl:-musl-gcc}"
  else
    # musl targets ship self-contained libc; rust-lld avoids needing musl-gcc.
    rustflags="${rustflags} -C linker=rust-lld -C link-self-contained=yes"
    # Crates with C code (ring) still need a C compiler for the musl target.
    cc_var="CC_${target//-/_}"
    if command -v gcc >/dev/null 2>&1 && [[ -z "${!cc_var:-}" ]]; then
      export "${cc_var}=gcc"
    fi
  fi
fi
export RUSTFLAGS="$rustflags"

cargo build --release --target "$target" --manifest-path "$api_dir/Cargo.toml"

binary="${CARGO_TARGET_DIR:-$api_dir/target}/$target/release/fynora-api"
output_dir="$api_dir/target/$target/release"
output="$output_dir/fynora-api"

if [[ ! -f "$binary" ]]; then
  echo "build finished but $binary is missing" >&2
  exit 1
fi

if [[ "$binary" != "$output" ]]; then
  mkdir -p "$output_dir"
  cp "$binary" "$output"
fi

echo "built $output"
