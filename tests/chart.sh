#!/usr/bin/env bash
# chart.yml's package step with a real helm: the chart takes the tag's version, bare, and deploys the
# image the tag names by default.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
package=$(step "$(pwd)/.github/workflows/chart.yml" chart package) || { echo "FAIL: no step package"; exit 1; }

work=$(mktemp -d)
mkdir -p "$work/helm/templates"
printf 'apiVersion: v2\nname: demo\nversion: 0.0.0\n' > "$work/helm/Chart.yaml"

(cd "$work" && env TAG=v1.2.3 CHART=helm RUNNER_TEMP="$work" bash -euo pipefail -c "$package" >/dev/null 2>&1)
check "packaged at the tag's version" "demo-1.2.3.tgz" "$(ls "$work/chart" 2>/dev/null)"
check "the chart version is bare, appVersion the image tag" "1.2.3 v1.2.3" \
  "$(tar -xzOf "$work/chart/demo-1.2.3.tgz" demo/Chart.yaml 2>/dev/null | "${PYTHON:-python3}" -c '
import sys, yaml
c = yaml.safe_load(sys.stdin)
print(c["version"], c["appVersion"])')"

rm -rf "$work/chart"
(cd "$work" && env TAG= CHART=helm RUNNER_TEMP="$work" bash -euo pipefail -c "$package" >/dev/null 2>&1)
check "an empty tag fails before packaging" "1 nothing packaged" \
  "$? $([ -e "$work/chart" ] && echo packaged || echo "nothing packaged")"

push=$(step "$(pwd)/.github/workflows/chart.yml" chart push) || { echo "FAIL: no step push"; exit 1; }
# A helm whose first $FAILS pushes fail, and a sleep that only records how long it was asked for.
mkdir -p "$work/bin"
cat > "$work/bin/helm" <<'EOF'
#!/usr/bin/env bash
[ "$1" = registry ] && { cat >/dev/null; exit 0; }
n=$(( $(cat "$WORK/pushes" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$WORK/pushes"
[ "$n" -gt "$FAILS" ]
EOF
printf '#!/bin/sh
echo "$1" >> "$WORK/sleeps"
' > "$work/bin/sleep"
chmod +x "$work/bin/helm" "$work/bin/sleep"
mkdir -p "$work/chart" && touch "$work/chart/demo-1.2.3.tgz"
push_with() {
  rm -f "$work/pushes" "$work/sleeps"
  env PATH="$work/bin:$PATH" WORK="$work" FAILS="$1" TOKEN=t REGISTRY=ghcr.io GITHUB_ACTOR=a \
    GITHUB_REPOSITORY=Owner/Repo RUNNER_TEMP="$work" bash -eo pipefail -c "$push" >/dev/null 2>&1
  echo "$? $(cat "$work/pushes") $(paste -sd, "$work/sleeps" 2>/dev/null)"
}
check "a push the registry misses is retried until it goes through" "0 3 15,30" "$(push_with 2)"
check "a push that keeps failing fails after four attempts" "1 4 15,30,45" "$(push_with 9)"

exit $fail
