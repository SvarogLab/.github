# .github

Shared configuration for the SvarogLab and slipmesh repositories: the reusable workflows under
[`.github/workflows/`](.github/workflows/), and the Renovate preset described below.

## Renovate preset

[`default.json`](default.json) is the Renovate preset these repositories share. Renovate runs self-hosted, hourly
around the clock, and only on a repository that carries its own configuration: one without is skipped, and
no onboarding pull request is ever opened. It opens pull requests and never merges them.

A repository opts in with a `renovate.json` at its root:

```json
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": ["github>SvarogLab/.github"]
}
```

What the preset sets on top of `config:recommended`:

- **Conventional subjects that are not release subjects.** Every update is `build(deps): ...`, and a GitHub Actions
  one `ci(deps): ...`. Pull requests are squash-merged with their title as the subject, so that is what
  `git-cliff` files in the changelog, and nothing Renovate opens takes the `chore: release vX` shape.
- **The shared workflows stay put.** A caller's `uses: SvarogLab/.github/...@vX` is left alone: a new tag can
  need new inputs or secrets from the caller, so it moves by hand.
- **No dependency dashboard issue.** Open pull requests are the list of what is pending.
- **No pull request caps.** Each run opens one for every update published since the last, instead of spreading
  them over later runs.
- **Rebased whenever `main` moves.** A pull request's checks ran against the `main` it was opened on; merging
  another one first leaves that combination untested. `rebaseWhen: behind-base-branch` has the next run rebase
  every pull request that has fallen behind, so its checks run again on top of what was merged.
- **Compatible updates in one pull request.** Every minor and patch update from 1.0 up, and every patch below
  it, arrives in one `non-major` pull request per branch. Apart, each rewrites a neighbouring line of
  `Cargo.toml`, and every merge leaves the rest conflicting until the next run rebases them. A 0.x minor changes
  the API and keeps a pull request of its own, as does a major.
- **The lock file refreshed every Monday.** The updates above reach what `Cargo.toml` names. A crate that only
  another dependency asks for stays at its locked version, a yanked or vulnerable one included, so once a week,
  before 04:00 UTC, one `lock file maintenance` pull request moves everything in `Cargo.lock` to the newest version
  its requirements allow. Between Mondays, `cargo audit` in the shared `rust.yml` is what reports a vulnerable one.
- **`kube` and `k8s-openapi` move together.** `kube` pins the `k8s-openapi` minor it builds against, so they
  arrive as one pull request, a `kube` major included, instead of two that each fail to build.
- **Every release branch, fixes only.** Renovate works on the default branch and on each `release-X.Y` branch,
  every one checked on its own. A release branch gets patch and digest updates and no minor or major one, so a
  dependency tagged by release line stays on the line of the branch it is on. Its lock file is not refreshed
  either: that would bring in minor versions. A newer patch is offered even where
  a newer minor exists, in a branch of its own. Its pull requests carry the branch in the title,
  `... (release-X.Y)`, and their branches are named `renovate/release-X.Y-...`; the configuration is read from
  the default branch only.
- **Requirements follow the release.** An update raises the requirement to the version it brings, `"1.0.151"` to
  `"1.0.154"`, a release inside the range included. A repository with `Cargo.lock` gets the lock file moved in
  the same pull request; one without has no other place where that release would show up. A library that must
  not raise its consumers' minimum sets `"rangeStrategy": "update-lockfile"` for its `dependencies`.

`tests/renovate.sh` checks this by running Renovate in dry-run on fixture repositories, one with `Cargo.lock`
and one without. It runs Renovate through `npx`, which needs Node 24 or later, and its lookups on github.com need a
token in `GITHUB_COM_TOKEN`, such as `GITHUB_COM_TOKEN=$(gh auth token)`:

```sh
tests/renovate.sh
```

A repository changes any of this for itself by adding keys next to `extends` in its own `renovate.json`. This one
does: the actions its workflows use, and the CI tools they pin as `*_VERSION` variables with a `# renovate:`
comment, arrive in one pull request. An action update reaches no caller until a release of this repository, so
that pull request is merged when the next release is prepared.

## Shared workflows

Reusable workflows under [`.github/workflows/`](.github/workflows/), called by a version tag:
`uses: SvarogLab/.github/.github/workflows/<name>.yml@<version>`, `<version>` being a tag such as `v4.1.0`. A
ruleset makes `v*` tags immutable - they can be neither moved nor deleted - so a caller always runs exactly the
workflows it was last checked against. A change here ships as a new tag, and each repository moves to it in a pull
request of its own.

- [`rust.yml`](.github/workflows/rust.yml) - the checks of every pull request and push: `cargo fmt`,
  `cargo audit`, `cargo deny check licenses bans sources` against the caller's `deny.toml`, the notices rendered
  where the caller has `about.toml`, and clippy and the tests on each arch's own runner for the musl target. All
  run with `--locked`: the caller commits `Cargo.lock`, and one out of step with `Cargo.toml` fails the run. A crate
  linking a system library that musl has no build of, such as pcsc-lite, sets `linux-libc: gnu`; `apt-packages`
  names the Debian packages a build or its tests need, such as `libpcsclite-dev`.
- [`release-commit.yml`](.github/workflows/release-commit.yml) - tells a merged release pull request from any
  other push. Its `version` output is set only for a `chore: release vX.Y.Z` commit, so nothing else that lands is
  built; `prerelease` and `latest` say how to mark the release.
- [`rust-build.yml`](.github/workflows/rust-build.yml) - the release binaries `binaries` names, built for amd64
  and arm64 on the same target as `rust.yml`, with the same `linux-libc` and `apt-packages`, and uploaded as
  `binaries-<arch>` with their notices. A `gnu` binary links the system's glibc and runs where it is no older
  than the runner's.
- [`windows.yml`](.github/workflows/windows.yml) - clippy and the tests on Windows, for the MSVC target on each
  arch's own runner; `args` chooses what they cover, such as `-p name`. Code behind `cfg(windows)` compiles to
  nothing on Linux, so a Windows part of a workspace is checked only here.
- [`windows-build.yml`](.github/workflows/windows-build.yml) - the Windows release binaries `binaries` names,
  without `.exe`, uploaded as `binaries-windows-<arch>` with their notices.
- [`image.yml`](.github/workflows/image.yml) - builds the caller's Dockerfile for amd64 and arm64 from those
  binaries, lays their notices on top at `/usr/share/licenses/<repo>/`, and pushes it as `sha-<commit>` to
  `ghcr.io/<owner>/<repo>`, lowercased. The Dockerfile copies `target/${TARGETARCH}/release/<name>` and compiles
  nothing.
- [`promote.yml`](.github/workflows/promote.yml) - retags that `sha-<commit>` image as the release, by digest;
  `+` in the tag becomes `-`.
- [`chart.yml`](.github/workflows/chart.yml) - packages the Helm chart in `helm/`, or the directory `path`
  names, at the release's version, bare, with the tag as its `appVersion`, and pushes it to
  `oci://ghcr.io/<owner>/<repo>`, where it lands as `ghcr.io/<owner>/<repo>/<chart name>`. A chart whose image
  defaults to `ghcr.io/<owner>/<repo>` tagged `.Chart.AppVersion` deploys the image `promote.yml` tagged.
- [`tag-release.yml`](.github/workflows/tag-release.yml) - tags the release commit once it is built, so a failed
  build leaves no tag.
- [`release.yml`](.github/workflows/release.yml) - creates the GitHub Release for the tag, with the binaries
  (`download-binaries`) and their notices, the chart (`download-chart`), or files `prepare` stages, and the tag's
  `CHANGELOG.md` section as its notes.
- [`release-pr.yml`](.github/workflows/release-pr.yml) - opens the release pull request: the next version
  `git-cliff` computes from the commits since the last tag, the version files moved to it by the caller's `bump`
  shell, `Cargo.lock` moved with them where the caller commits one, and `CHANGELOG.md` regenerated. It is pushed
  and opened as the CI app below, so CI runs on it.

A repository releasing binaries, an image and a chart wires them together like this; `release-pr.yml` is started
by hand from the Actions tab, and merging the pull request it opens releases:

```yaml
# .github/workflows/ci.yml
name: CI

on:
  push:
    branches: [main]
  pull_request:
  # cargo audit depends on the advisory database, not on the commit.
  schedule:
    - cron: "17 5 * * 1"

permissions:
  contents: read

jobs:
  checks:
    uses: SvarogLab/.github/.github/workflows/rust.yml@<version>

  release-commit:
    if: github.event_name == 'push'
    uses: SvarogLab/.github/.github/workflows/release-commit.yml@<version>

  build:
    needs: [release-commit, checks]
    if: needs.release-commit.outputs.version != ''
    uses: SvarogLab/.github/.github/workflows/rust-build.yml@<version>
    with:
      binaries: example

  # Builds the image from placeholders and pushes nothing, so a Dockerfile the release build would
  # fail on fails the pull request.
  image-check:
    if: github.event_name == 'pull_request'
    uses: SvarogLab/.github/.github/workflows/image.yml@<version>
    permissions:
      contents: read
      packages: write
    with:
      push: false
      binaries: example

  image:
    needs: build
    uses: SvarogLab/.github/.github/workflows/image.yml@<version>
    permissions:
      contents: read
      packages: write

  promote:
    needs: [release-commit, image]
    uses: SvarogLab/.github/.github/workflows/promote.yml@<version>
    permissions:
      contents: read
      packages: write
    with:
      tag: ${{ needs.release-commit.outputs.version }}

  chart:
    needs: [release-commit, promote]
    uses: SvarogLab/.github/.github/workflows/chart.yml@<version>
    permissions:
      contents: read
      packages: write
    with:
      tag: ${{ needs.release-commit.outputs.version }}

  tag:
    needs: [release-commit, chart]
    uses: SvarogLab/.github/.github/workflows/tag-release.yml@<version>
    permissions:
      contents: write
    with:
      version: ${{ needs.release-commit.outputs.version }}

  release:
    needs: [release-commit, tag]
    uses: SvarogLab/.github/.github/workflows/release.yml@<version>
    permissions:
      contents: write
    with:
      tag: ${{ needs.release-commit.outputs.version }}
      latest: ${{ needs.release-commit.outputs.latest == 'true' }}
      prerelease: ${{ needs.release-commit.outputs.prerelease == 'true' }}
      download-binaries: true
      download-chart: true
      prepare: cp binaries/amd64/release/example example-linux-amd64
      assets: example-linux-amd64
```

```yaml
# .github/workflows/release-pr.yml
name: Release PR

on:
  workflow_dispatch:
    inputs:
      version:
        description: Version to release; empty computes it from the commits since the last tag.
        required: false

permissions:
  contents: read

jobs:
  release-pr:
    uses: SvarogLab/.github/.github/workflows/release-pr.yml@<version>
    permissions:
      contents: read
    with:
      version: ${{ inputs.version }}
      bump: sed -i "s/^version = \".*\"/version = \"$VERSION_NUMBER\"/" Cargo.toml
    secrets:
      CI_APP_PRIVATE_KEY: ${{ secrets.CI_APP_PRIVATE_KEY }}
```

A repository without binaries leaves out `build`, the image jobs and `download-binaries`; one without a chart
leaves out `chart` and `download-chart`. One that also ships Windows binaries checks them in every pull request
and builds them next to `build`; `download-binaries` then unpacks them at `binaries/windows-<arch>/release/`:

```yaml
  windows:
    uses: SvarogLab/.github/.github/workflows/windows.yml@<version>
    with:
      args: -p example

  windows-build:
    needs: [release-commit, checks, windows]
    if: needs.release-commit.outputs.version != ''
    uses: SvarogLab/.github/.github/workflows/windows-build.yml@<version>
    with:
      binaries: example
      build-args: -p example
```

and `release` then needs `[release-commit, tag, windows-build]`.

### Third-party licenses

A Rust repository calling these workflows carries three files at its root:

- `deny.toml`, the [cargo-deny](https://embarkstudios.github.io/cargo-deny/) policy `rust.yml` checks every pull
  request against: the licenses its dependencies may carry, given the repository's own, and the sources it takes
  crates from. A repository without one fails the check.
- `about.toml` and `about.hbs`, the [cargo-about](https://embarkstudios.github.io/cargo-about/) configuration and
  template the notices are rendered from. A repository that ships no binaries can leave them out; one that has them
  gets them rendered in every pull request too, so a license `about.toml` does not accept fails there.

Every binary ships with its notices, staged next to it at `<arch>/release/` in the `binaries-<arch>` artifact. The
artifact is one tar of that tree, since the artifact store drops file modes: binaries arrive as 0755, notices as
0644, and `image.yml` and `release.yml` unpack it.

- `THIRD-PARTY-NOTICES`, the crates it links, covering both arches' dependency graphs, so every copy is the same.
- `COPYRIGHT-rust-std.html`, the standard library and what it is built from, as the toolchain ships it.
- `COPYRIGHT-musl`, the C library the musl target links statically. A `gnu` binary has none: it links the system's
  glibc dynamically.

A Windows binary carries `THIRD-PARTY-NOTICES` for its own crate graph and `COPYRIGHT-rust-std.html`; it links
the system's C runtime dynamically. `release.yml` attaches its crates' notices as `THIRD-PARTY-NOTICES-windows`.

`image.yml` lays them on top of the image at `/usr/share/licenses/<repo>/` from a build context of their own: the
Dockerfile and its `.dockerignore` need nothing for them. `release.yml` with `download-binaries` attaches them to
the GitHub Release, set aside before `prepare` runs, and fails when another asset has the same file name.

`image.yml` with `push: false` needs `packages: write` too, which it declares for its release build: a pull
request from a fork, whose token is read-only, cannot run it.

### CI app

`release-pr.yml` pushes and opens its pull request as the organisation's GitHub App. The organisation needs:

- a GitHub App (Settings → Developer settings → GitHub Apps), installable only on that account, without a
  webhook, with Contents and Pull requests set to Read and write, installed on the repositories that release;
- its client ID in the organisation variable `CI_APP_CLIENT_ID`;
- its private key in the organisation secret `CI_APP_PRIVATE_KEY`, visible to all repositories, since every one
  that releases calls `release-pr.yml`. GitHub passes no secret to a pull request from a fork.

### Checking a change before pushing it

`tests/*.sh` test the workflows' steps by running them. `tests/image.sh` builds with `docker buildx` and skips the
builds where there is none; with `TEST_REGISTRY` naming a registry such as `localhost:5000`, it also pushes by
digest. `tests/chart.sh` needs `helm`. CI also runs `tests/windows-build.sh` on a Windows runner, in Git Bash.
[zizmor](https://docs.zizmor.sh/) audits the workflows for unsafe defaults:

```sh
for t in tests/*.sh; do [ "$t" = tests/lib.sh ] || "$t"; done
zizmor --offline --config .github/zizmor.yml .github/workflows
```

CI runs the tests, not zizmor.
