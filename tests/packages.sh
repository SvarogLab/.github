#!/usr/bin/env bash
# The package step of rust.yml's tests and rust-build.yml's build, with sudo replaced on PATH: musl
# needs musl-tools for crates with a C part, and the caller's apt-packages come on top.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

work=$(mktemp -d); bin=$work/bin; mkdir "$bin"
cat > "$bin/sudo" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$SUDO_LOG"
SH
chmod +x "$bin/sudo"

for at in "rust.yml test" "rust-build.yml build"; do
  read -r yml job <<<"$at"
  script=$(step ".github/workflows/$yml" "$job" packages) || { echo "FAIL: no step packages in $yml"; exit 1; }
  # run <libc> <apt-packages>: what sudo ran
  run() {
    : > "$work/log"
    env PATH="$bin:$PATH" SUDO_LOG="$work/log" LINUX_LIBC="$1" APT_PACKAGES="$2" \
      bash -euo pipefail -c "$script" >/dev/null 2>&1
    paste -sd'|' "$work/log"
  }
  check "$yml: musl installs musl-tools" \
    "apt-get update|apt-get install -y --no-install-recommends musl-tools" "$(run musl '')"
  check "$yml: the caller's packages come on top" \
    "apt-get update|apt-get install -y --no-install-recommends musl-tools dbus-daemon systemd" "$(run musl 'dbus-daemon systemd')"
  check "$yml: gnu with packages installs only those" \
    "apt-get update|apt-get install -y --no-install-recommends libpcsclite-dev" "$(run gnu libpcsclite-dev)"
  check "$yml: gnu without packages installs nothing" "" "$(run gnu '')"
done
exit $fail
