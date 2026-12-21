# nitter.tiekoetter.com

Patch-based builds for <https://nitter.tiekoetter.com>. To adapt the builds for
another instance, keep upstream code in the submodules and maintain your changes
in the corresponding patch directory.

| Build | Upstream source | Patch directory | Published image |
| --- | --- | --- | --- |
| Nitter | [`zedeus/nitter`](https://github.com/zedeus/nitter) | [`patches/`](patches/) | `ghcr.io/tiekoetter/nitter:latest` |
| Shitter / mv12star | [`nitter-mv12star`](https://codeberg.org/shitter/shitter) | [`patches-mv12star/`](patches-mv12star/) | `ghcr.io/tiekoetter/nitter:mv12star` |

## Get the sources

Fork this repository first if you want to publish your own images, then clone
your fork instead of the URL below.

```sh
git clone --recurse-submodules https://github.com/tiekoetter/nitter.git
cd nitter
```

For an existing checkout, run `git submodule update --init --recursive`.

## Customize an instance

### Change text, links, and branding

Edit patches in the directory for the build you want to change. Apply equivalent
changes to both directories if you deploy both variants.

| What to change | Where to change it |
| --- | --- |
| About-page text, instance links, donation link | `branding.patch` in the selected patch directory |
| Shitter's public logo, favicons, app icons, default hostname and Twitter replacement | [`nitter-branding.patch`](patches-mv12star/nitter-branding.patch) |
| Shitter's theme-colored browser favicon | [`theme-favicons.patch`](patches-mv12star/theme-favicons.patch) |
| Shitter's automatic Dracula light/dark palette | [`theme-light-dracula.patch`](patches-mv12star/theme-light-dracula.patch) |
| Custom Markdown homepage implementation | `homepage-markdown.patch` in the selected patch directory |
| Search, profile, and RSS controls | `feature-controls.patch` in the selected patch directory |
| Independent image/video proxy preferences and locks | `proxy-locks.patch` in the selected patch directory |
| Transient-error status codes and headers for caching proxies | `transient-error-signals.patch` in the selected patch directory |
| Upstream and build-wrapper commit information | `instance-info-commits.patch` in the selected patch directory |

Keep source, issue, and commit links pointing to the appropriate upstream;
changing public branding should not obscure where the code comes from.
Do not copy the `shitter-*` backports from [`patches/`](patches/) into the
Shitter series: that upstream already includes those changes.

On Shitter, SVG-capable browsers use a favicon colored to match the selected
theme. The automatic themes and Dracula follow the browser/system light/dark
setting; browsers without SVG favicon support retain the default PNG icons.

### Configure runtime behavior

Set instance-specific values in the deployed `nitter.conf`, rather than rebuilding
for every setting:

- Set `title`, `hostname`, and `https` in `[Server]`.
- Set `customHomepage` in `[Config]` to a Markdown file available inside the
  container. Mount that file when deploying; leave the setting empty to use
  the normal homepage.
- Use `enableSearch`, `enableProfiles`, and the `enableRSS*` settings in
  `[Config]` to control available features. With `enableSearch = false`, the
  Shitter navbar accepts usernames (with or without `@`) and x.com links (or
  existing twitter.com aliases), redirecting them to their local equivalents
  without checking whether the user exists. Other text searches remain disabled.
  A bare word counts as a username only when submitted from the navbar field, so
  `/search?q=word` URLs still show the disabled page; `@name` redirects either
  way. Link query strings and fragments (such as share-tracking parameters) are
  dropped, and X app pages such as `/home` or `/settings` are not rewritten,
  whether pasted as links or typed as names.
- Set `proxyImages` and `proxyVideos` in `[Preferences]`. Set their corresponding
  `proxyImagesLock` and `proxyVideosLock` values to `true` to prevent user overrides.

Use the patched `nitter.example.conf` as the reference for the selected upstream.
Consult that upstream's deployment instructions for sessions and Redis setup.

### Add or update source patches

1. Start with a clean checkout of the selected submodule.
2. Apply its existing series with [`scripts/apply-patches.sh`](scripts/apply-patches.sh).
3. Make the source change and generate a patch relative to the already-patched
   baseline, so it does not duplicate earlier patches.
4. Save the patch in the corresponding patch directory, or update the patch
   that already owns the behavior.
5. Apply the complete series to another clean checkout and run the checks below.

The helper applies `*.patch` in filename order, followed by `*.diff` in filename
order. Choose filenames with that order in mind. Keep Docker image-argument
overrides in the final `zz-build-tools.patch`; do not reapply a series to an
already-patched checkout.

For the Shitter build, retain [`htmlparser-compat.patch`](patches-mv12star/htmlparser-compat.patch)
while using Markdown 0.8.8. It makes both consumers use the standard-library HTML
parser, avoiding colliding generated object filenames during linking.

## Build locally

Choose one variant and apply its patches to a clean submodule:

```sh
# Shitter / mv12star:
SOURCE=nitter-mv12star
PATCHES=patches-mv12star
COMPILER=mv12star

# For original Nitter, use these values instead:
# SOURCE=zedeus/nitter
# PATCHES=patches
# COMPILER=nim

./scripts/apply-patches.sh "$SOURCE" "$PATCHES"
docker build --platform linux/amd64 -t nitter:local \
  --build-arg NIM_IMAGE="$(./scripts/build-tools.sh image "$COMPILER")" \
  --build-arg ALPINE_IMAGE="$(./scripts/build-tools.sh image alpine)" \
  --build-arg NITTER_UPSTREAM_DATE="$(git -C "$SOURCE" show -s --format=%cd --date=format:%Y.%m.%d HEAD)" \
  --build-arg NITTER_UPSTREAM_HASH="$(git -C "$SOURCE" rev-parse HEAD)" \
  --build-arg NITTER_FORK_HASH="$(git rev-parse HEAD)" \
  --build-arg NITTER_FORK_REPOSITORY=YOUR_OWNER/YOUR_REPOSITORY \
  "$SOURCE"
```

Replace `YOUR_OWNER/YOUR_REPOSITORY` with your GitHub repository. Both image
arguments are required; [`build-tools.json`](build-tools.json) supplies their
versions. Local builds use pinned upstream images without requiring GHCR mirrors.

## Publish from your own repository

1. Enable GitHub Actions and allow workflows to publish packages.
2. Change each image's `mirror` field in [`build-tools.json`](build-tools.json)
   to a GHCR repository you can publish to.
3. Run **Build and publish Docker image** from the Actions tab. Select `all`,
   `nitter`, or `mv12star`; disable `publish` for a test-only run.
4. To use scheduled upstream update PRs, allow GitHub Actions to create pull
   requests in the repository settings.

Application image names follow the GitHub repository automatically. Original
Nitter uses `:latest`; Shitter uses `:mv12star`, with `-mv12star` suffixes on
branch, release, and SHA tags.

PRs and branch pushes test affected builds; shared changes and tags test both.
Every build verifies tool images, runs the Nim customization tests, builds the
application and assets, and starts the runtime image with Redis. About-page,
homepage, CSS, and favicon checks must pass before publishing. These smoke tests
use empty sessions and do not contact Twitter.
The initial readiness request retries startup failures, including connection
resets, within a bounded retry window. On failure, inspect the container state
and logs printed by the smoke test before changing the timeout.

Publishing automatically copies and verifies the required base images in GHCR.
PRs and non-publishing runs use upstream images directly, so candidate tool
versions do not need to be mirrored first.

## Update build tools

- Change versions in [`build-tools.json`](build-tools.json), not in Docker
  patch context. Update an image's `tag` and `digest` together; retain variant
  suffixes such as `alpine-regular`.
- Open a PR so both builds validate the new compiler and runtime images.
- To automate this, enable the [Renovate GitHub App](https://github.com/apps/renovate)
  for your repository and merge its onboarding PR if offered.
- Edit [`renovate.json`](renovate.json) to change the schedule, grouping, or
  concurrency. Non-major updates are grouped weekly; majors remain separate,
  and automerging is disabled.

Renovate manages Nim, Alpine, BuildKit, Redis, Go, Buildx, and crane.
Dependabot separately updates GitHub Actions. No Renovate token is needed in
the workflows. Older versions in patch removal/context lines should stay
unchanged: `zz-build-tools.patch` supplies the actual build arguments.

## Update upstream code

Run **Update Nitter submodules** manually or leave its daily schedule enabled.
It opens one PR per upstream, checks the corresponding patch series, and starts
a non-publishing build. If a patch no longer applies, rebase that patch against
the proposed upstream version before merging.

For a manual update, use an unmodified submodule checkout:

```sh
git submodule update --init --remote -- nitter-mv12star
git add nitter-mv12star
```

Use `zedeus/nitter` instead for original Nitter. Commit the submodule pointer in
this wrapper repository, not a copy of the upstream files.

## Test changes

Run the build-selection and toolchain automation checks from the repository root:

```sh
bash tests/test-build-scripts.sh
node --test tests/build-tools.test.mjs
```

CI installs the PCRE runtime in each compiler container and tests a writable
temporary copy of the patched source. Keep the checkout read-only: Nimble may
generate dependency-path files or update its configuration during testing.

### Keep a local Nim test environment

Install a native Nim distribution under `.temp/nim/`. Keep its dependencies,
caches, and test binaries under `.temp/` as well; the entire directory is
gitignored and can be reused between test runs.

After applying the selected patch series, run:

```sh
ROOT="$PWD"
export PATH="$ROOT/.temp/nim/bin:$PATH"
export NIMBLE_DIR="$ROOT/.temp/nimble"
SOURCE=nitter-mv12star # or zedeus/nitter

(
  cd "$SOURCE"
  nimble --nimbleDir:"$NIMBLE_DIR" install -y --depsOnly
  nimble --nimbleDir:"$NIMBLE_DIR" c -r --path:src \
    --nimcache:"$ROOT/.temp/nimcache" --out:"$ROOT/.temp/test-customizations" \
    "$ROOT/tests/test_fork_customizations.nim"
)
```

Use separate cache/output paths when running both variants concurrently.
For a full native application build, also export `NITTER_UPSTREAM_DATE` and
`NITTER_UPSTREAM_HASH` using the metadata commands in the Docker example, then
run `nimble --nimbleDir:"$NIMBLE_DIR" build` inside the selected source directory.

Native checks do not replace the Docker build and runtime tests. Open a PR or
dispatch a non-publishing build to validate the exact Linux toolchain from the
manifest.

The project is licensed under AGPL-3.0, following upstream Nitter.
