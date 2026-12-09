# nitter.tiekoetter.com

This repository is the fork and build wrapper used for
<https://nitter.tiekoetter.com>.

Upstream Nitter is tracked as the `zedeus/nitter` submodule. Local changes live
in `patches/` and are applied by the Docker image workflow before building the
image published to GHCR.

The [Shitter fork](https://codeberg.org/shitter/shitter) (formerly
`mv12star/nitter`) is tracked independently as `nitter-mv12star`, with its own
patch series in [`patches-mv12star/`](patches-mv12star/). Its image is published
as `ghcr.io/tiekoetter/nitter:mv12star`. The existing upstream image and tags,
including `:latest`, remain separate.

## Fork patches

The fork series ports the local instance About page and donation link, build
metadata, mirrored Docker bases and Redis dependency workaround, feature
controls, custom Markdown homepage, independent image/video proxy preferences
and locks, and transient-error responses for caching proxies.

[`nitter-branding.patch`](patches-mv12star/nitter-branding.patch) restores the
Nitter navbar logo, favicons, touch/app icons, and default hostname/link
replacement. Existing Nitter-facing text is retained. Source, commit, issue,
and instance-directory links still point to the actual Codeberg upstream.
The `shitter-*` backports in `patches/` are not reapplied to the fork, which
already includes those changes and newer implementations.

## Building

```sh
git clone --recurse-submodules https://github.com/tiekoetter/nitter.git
cd nitter
# Choose one patch series; start with a clean submodule.
./scripts/apply-patches.sh                           # zedeus/nitter + patches/
./scripts/apply-patches.sh nitter-mv12star patches-mv12star
docker build --platform linux/amd64 -t nitter-mv12star:local \
  --build-arg NIM_IMAGE="$(./scripts/build-tools.sh image mv12star)" \
  --build-arg ALPINE_IMAGE="$(./scripts/build-tools.sh image alpine)" \
  --build-arg NITTER_UPSTREAM_DATE="$(git -C nitter-mv12star show -s --format=%cd --date=format:%Y.%m.%d HEAD)" \
  --build-arg NITTER_UPSTREAM_HASH="$(git -C nitter-mv12star rev-parse HEAD)" \
  --build-arg NITTER_FORK_HASH="$(git rev-parse HEAD)" \
  --build-arg NITTER_FORK_REPOSITORY=tiekoetter/nitter \
  nitter-mv12star
```

The image arguments are required; versions come from
[`build-tools.json`](build-tools.json), not from editable patch context.
For the original Nitter build, use `image nim` and the `zedeus/nitter` context
and metadata instead. The fork retains upstream's Debian builder and Alpine
runtime rather than using the older Nitter builder.

Pull requests and branch pushes build only affected forks. Shared changes and
tags build both. Manual runs of **Build and publish Docker image** can select
`all`, `nitter`, or `mv12star`, and disable publishing. Fork branch, release,
and SHA tags have a `-mv12star` suffix; only the fork's default-branch build
updates `:mv12star`.

All builds first verify the selected upstream image digests and the pinned
Go/crane tools. PRs and non-publishing manual runs use upstream images directly,
so a proposed image version does not need to exist in GHCR yet. Publishing runs
automatically invoke **Mirror Docker base images**, verify that each GHCR copy
matches the upstream linux/amd64 digest, and only then build against those
immutable mirror references. No manual mirror bootstrap is required.

Both builds run the customization tests with their selected Nim compiler and
build the application, CSS, and Markdown using the selected Buildx/BuildKit.
Before any application image is pushed, its runtime container must start with
Redis and serve the About page, disabled-search homepage, CSS, and favicon.
Smoke tests use empty sessions and do not call Twitter.

The scheduled **Update Nitter submodules** workflow opens a separate update PR
for each upstream, checks its own patch series, and dispatches a non-publishing
build. This also validates bot-created PRs, which do not trigger PR workflows.

## Automatic tool updates

[`renovate.json`](renovate.json) manages both Nim image variants, Alpine,
BuildKit, the Redis smoke-test image, Buildx, Go, and crane. Image references
include immutable digests; Nim's Alpine/Debian suffixes are preserved.
Non-major updates are grouped into a weekly toolchain PR, while major updates
are separate. Automerging is disabled.

Enable the [Renovate GitHub App](https://github.com/apps/renovate) for this
repository and merge its onboarding PR if offered. The configuration then opens
normal PRs that run the checks above for both forks. Dependabot continues
updating GitHub Actions; Renovate is limited to the toolchain manifest to avoid
duplicate action-update PRs. No Renovate token is needed in Actions.

Updating the manifest does not rewrite the frozen upstream versions in patch
removal/context lines. The final `zz-build-tools.patch` in each series replaces
Docker image references with the required build arguments.

## Validation

```sh
bash tests/test-build-scripts.sh
node --test tests/build-tools.test.mjs
# After applying the fork patches and installing its Nimble dependencies:
nim r --path:nitter-mv12star/src tests/test_fork_customizations.nim
```

The toolchain tests cover upstream-versus-mirror selection, immutable references,
copy/digest failures, Renovate extraction, and smoke-test failure cleanup.
Actual image compilation and container checks require Docker and run in CI.

For `nim check src/nitter.nim` inside either patched submodule, set
`NITTER_UPSTREAM_DATE` and `NITTER_UPSTREAM_HASH` as in the Docker command above.

The project is licensed under AGPL-3.0, following upstream Nitter.
