#!/usr/bin/env bash
# The notices and stage steps of windows-build.yml, with cargo and rustc replaced on PATH: the
# crates' notices cover both Windows arches' dependency graphs, the standard library's sit next to
# them, and all of it is staged next to the binaries under windows-<arch>/release/.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
notices=$(step .github/workflows/windows-build.yml build notices) || { echo "FAIL: no step notices"; exit 1; }
stage=$(step .github/workflows/windows-build.yml build stage) || { echo "FAIL: no step stage"; exit 1; }

work=$(mktemp -d); bin=$work/bin; mkdir "$bin"
cat > "$bin/cargo" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$CARGO_LOG"
while [ $# -gt 0 ]; do [ "$1" = -o ] && { mkdir -p "$(dirname "$2")"; echo notices > "$2"; }; shift; done
SH
cat > "$bin/rustc" <<'SH'
#!/usr/bin/env bash
[ "$*" = "--print sysroot" ] && echo "$SYSROOT"
SH
chmod +x "$bin/cargo" "$bin/rustc"
mkdir -p "$work/sysroot/share/doc/rust"
echo std > "$work/sysroot/share/doc/rust/COPYRIGHT-library.html"

target=x86_64-pc-windows-msvc
out=target/$target/release
run_notices() {
  (cd "$work" && env PATH="$bin:$PATH" CARGO_LOG="$work/cargo.log" SYSROOT="$work/sysroot" RUST_TARGET=$target \
    bash -euo pipefail -c "$notices" >/dev/null 2>&1)
  echo $?
}
check "notices step succeeds" "0" "$(run_notices)"
check "crate notices cover both Windows arches' graphs" \
  "about generate --locked --workspace --fail --target=x86_64-pc-windows-msvc --target=aarch64-pc-windows-msvc -o $out/THIRD-PARTY-NOTICES about.hbs" \
  "$(cat "$work/cargo.log")"
check "std notices from the toolchain" "std" "$(cat "$work/$out/COPYRIGHT-rust-std.html")"

run_stage() {
  rm -rf "$work/staged"
  (cd "$work" && env ARCH=amd64 RUST_TARGET=$target BINARIES="a b" bash -euo pipefail -c "$stage" >/dev/null 2>&1)
  echo $?
  tar -tf "$work/staged/binaries-windows-amd64.tar" 2>/dev/null | grep -v '/$' | LC_ALL=C sort
}
echo a > "$work/$out/a.exe"; echo b > "$work/$out/b.exe"
check "one tar of the binaries and notices at windows-<arch>/release/" \
  "0 windows-amd64/release/COPYRIGHT-rust-std.html windows-amd64/release/THIRD-PARTY-NOTICES windows-amd64/release/a.exe windows-amd64/release/b.exe" \
  "$(run_stage | tr '\n' ' ' | sed 's/ $//')"
check "the tar is all the artifact holds" "binaries-windows-amd64.tar" "$(ls "$work/staged")"
rm -f "$work/$out/b.exe"
check "a binary not built, no artifact" "1" "$(run_stage | head -1)"
exit $fail
