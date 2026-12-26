# nitter.tiekoetter.is

This is the build wrapper for my Nitter instance,
**[nitter.tiekoetter.is](https://nitter.tiekoetter.is)** (formerly
`nitter.tiekoetter.com`).

Nitter is a free, privacy-focused front end for Twitter/X. This repository does
not contain its source code. Instead, it takes the upstream projects, applies my
patches, and publishes the resulting Docker images.

- **Just want to browse?** Visit [nitter.tiekoetter.is](https://nitter.tiekoetter.is).
  JavaScript is required because of the bot protection.
- **Is it down?** Check the [status page](https://status.d420.de).
- **Need help or want to chip in?** Visit the [forum](https://forum.tiekoetter.com)
  or [donate](https://www.tiekoetter.com/donate).
- **Want to run your own instance?** You can use this repository as a starting
  point. See [Customize your own instance](#customize-your-own-instance).

## Available builds

| Build | Upstream source | My patches | Docker image |
| --- | --- | --- | --- |
| **Shitter / mv12star** (used by my instance) | [`shitter/shitter`](https://codeberg.org/shitter/shitter) | [`patches-mv12star/`](patches-mv12star/) | `ghcr.io/tiekoetter/nitter:mv12star` |
| **Original Nitter (paused)** | [`zedeus/nitter`](https://github.com/zedeus/nitter) | [`patches/`](patches/) | `ghcr.io/tiekoetter/nitter:latest` |

Images are built for `linux/amd64`. They include my instance's branding and
links, so change those before running a public instance of your own.

### What the patches add

- Instance branding and an optional custom homepage written in Markdown
- Switches to turn search, profiles, and RSS feeds on or off
- Separate image and video proxy settings, which can be locked for all users
- Clearer error responses for caching proxies
- Upstream and wrapper commit details on the About page
- Shitter only: theme-colored favicons and automatic light/dark Dracula

## Quick start: build locally

You need Git, Docker, and a Bash-compatible shell.

**1. Get the sources.** To publish your own images, fork this repository first
and clone your fork instead.

```sh
git clone --recurse-submodules https://github.com/tiekoetter/nitter.git
cd nitter
```

Already cloned it? Run `git submodule update --init --recursive`.

**2. Choose a build.**

```sh
# Shitter / mv12star
SOURCE=nitter-mv12star
PATCHES=patches-mv12star
COMPILER=mv12star

# Or original Nitter
# SOURCE=zedeus/nitter
# PATCHES=patches
# COMPILER=nim
```

**3. Apply the patches and build.** Run this in the same shell, and replace
`YOUR_OWNER/YOUR_REPOSITORY` with your GitHub repository.

```sh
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

This creates the image `nitter:local`. Apply the patches only once per clean
submodule checkout. Both image arguments are required; their versions come from
[`build-tools.json`](build-tools.json), and local builds do not need the GHCR
mirrors.

To run the image, you also need a `nitter.conf`, Redis, and sessions. Follow the
deployment instructions of the upstream project you chose.

## Customize your own instance

Most behavior can be changed in `nitter.conf` without rebuilding. Branding and
code changes are made through patches.

### Settings in `nitter.conf`

Use the patched `nitter.example.conf` in your chosen source directory as a
reference.

| Section | Setting | What it does |
| --- | --- | --- |
| `[Server]` | `title`, `hostname`, `https` | Sets the instance's name and address |
| `[Config]` | `customHomepage` | Path to a Markdown homepage inside the container. Mount the file when deploying, or leave empty for the normal homepage |
| `[Config]` | `enableSearch`, `enableProfiles`, `enableRSS*` | Turns features on or off |
| `[Preferences]` | `proxyImages`, `proxyVideos` | Sets whether media is proxied by default |
| `[Preferences]` | `proxyImagesLock`, `proxyVideosLock` | Set to `true` to stop users from changing the proxy settings |

<details>
<summary>What happens on Shitter when search is disabled?</summary>

With `enableSearch = false`, the navbar still accepts usernames (with or without
`@`) and x.com or twitter.com links, and redirects to the matching local page.
Other text searches remain disabled.

- Redirects do not check whether the user exists.
- A bare word counts as a username only when submitted from the navbar, so
  `/search?q=word` still shows the disabled page. `@name` redirects either way.
- Query strings and fragments in links, such as share-tracking parameters, are
  dropped.
- X app pages such as `/home` or `/settings` are not rewritten, whether pasted
  as links or typed as names.

</details>

### Branding and features

Edit the patch in the directory for your build. If you deploy both builds, make
equivalent changes in both directories.

| What to change | Patch |
| --- | --- |
| About page text, instance links, donation link | `branding.patch` |
| Custom Markdown homepage | `homepage-markdown.patch` |
| Search, profile, and RSS controls | `feature-controls.patch` |
| Image/video proxy preferences and locks | `proxy-locks.patch` |
| Error status codes and headers for caching proxies | `transient-error-signals.patch` |
| Upstream and wrapper commit information | `instance-info-commits.patch` |

These patches exist only for Shitter:

| What to change | Patch |
| --- | --- |
| Logo, favicons, app icons, default hostname, Twitter replacement | [`nitter-branding.patch`](patches-mv12star/nitter-branding.patch) |
| Theme-colored browser favicon | [`theme-favicons.patch`](patches-mv12star/theme-favicons.patch) |
| Automatic light/dark Dracula palette | [`theme-light-dracula.patch`](patches-mv12star/theme-light-dracula.patch) |

Browsers without SVG favicon support use the default PNG icons. Automatic themes
and Dracula follow the browser or system light/dark setting.

Please keep source, issue, and commit links pointing to the correct upstream so
that visitors can still find where the code comes from.

### Publish your own images

1. In your fork, enable GitHub Actions and allow workflows to publish packages.
2. In [`build-tools.json`](build-tools.json), change each image's `mirror` to a
   GHCR repository you can publish to.
3. In the Actions tab, run **Build and publish Docker image**. Turn off `publish` for a test-only run.
4. To receive upstream updates as pull requests, allow GitHub Actions to create
   pull requests in the repository settings.

Image names follow your GitHub repository automatically. The `:latest` tag is frozen while zedeus/nitter updates and builds are paused. Shitter uses `:mv12star`, and its branch, release, and SHA tags end in
`-mv12star`.

## Maintainer guide

### Add or change a patch

1. Start with a clean checkout of the submodule.
2. Apply the existing patches with [`scripts/apply-patches.sh`](scripts/apply-patches.sh).
3. Make your change and generate a patch against the already-patched source, so
   it does not repeat earlier patches.
4. Save it in the matching patch directory, or update the patch that already
   covers that behavior.
5. Apply the full series to another clean checkout and [run the tests](#run-the-tests).

Keep in mind:

- `*.patch` files are applied first in filename order, followed by `*.diff`
  files in filename order.
- `zz-build-tools.patch` must stay last. It contains the Docker image-argument
  overrides.
- Do not copy the `shitter-*` patches from [`patches/`](patches/) to the Shitter
  build. They are backports of changes it already includes.

### Update upstream code

The **Update Nitter submodules** workflow runs daily and can also be started
manually. It opens a pull request for mv12star, checks that the patches still
apply, and starts a test build without publishing. If a patch no longer applies,
rebase it against the new upstream version before merging.

To update manually, start with an unmodified submodule:

```sh
git submodule update --init --remote -- nitter-mv12star # or zedeus/nitter
git add nitter-mv12star                                 # or zedeus/nitter
```

Commit only the submodule pointer, not a copy of the upstream files.

When upstream changes its Nim or Alpine Docker tag, the submodule workflow
updates the Dockerfile patch and dispatches **Mirror Docker base images** from
the update branch. A minor tag such as `alpine:3.25` keeps an existing 3.25.x
pin. For a new release line the workflow records the exact Docker Hub release
and digest in `build-tools.json` before starting the mirror.

### Update build tools

Tool versions are defined in [`build-tools.json`](build-tools.json). Change them
there, not in the context lines of Docker patches.

- Update an image's `tag` and `digest` together, and keep variant suffixes such
  as `alpine-regular`.
- Open a pull request so the mv12star build tests the new versions.

[Renovate](https://github.com/apps/renovate) can automate updates for Nim,
Alpine, BuildKit, Redis, Go, Buildx, and crane. Enable the GitHub App for your
repository and merge its onboarding pull request if offered; workflows do not
need a token. Non-major updates are grouped weekly, major updates stay separate,
and nothing is merged automatically. Change this in
[`renovate.json`](renovate.json). Dependabot updates GitHub Actions separately.

### How CI works

- Pull requests and branch pushes test the affected builds. Shared changes and
  tags test mv12star.
- Each build verifies the tool images, runs the Nim customization tests, builds
  the application, and starts it with Redis.
- The About page, homepage, CSS, and favicons must pass their checks before an
  image is published. These tests use empty sessions and do not contact Twitter.
- Publishing copies and verifies the required base images in GHCR. Pull requests
  and test-only runs use the upstream images directly.

If the smoke test fails, check the container state and logs it prints before
changing the timeout. It already retries startup failures, including connection
resets, for a limited time.

### Run the tests

Check the build selection and toolchain scripts from the repository root:

```sh
bash tests/test-build-scripts.sh
node --test tests/build-tools.test.mjs
```

<details>
<summary>Run the Nim tests locally</summary>

Install a native Nim distribution under `.temp/nim/`. Dependencies, caches, and
test binaries also go in `.temp/`, which is ignored by Git and can be reused.

After applying the patches for your chosen build, run:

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

- Use separate cache and output paths to test both builds at the same time.
- For a full native build, also export `NITTER_UPSTREAM_DATE` and
  `NITTER_UPSTREAM_HASH` using the commands from the
  [Docker example](#quick-start-build-locally). Then run
  `nimble --nimbleDir:"$NIMBLE_DIR" build` inside the source directory.
- CI installs the PCRE runtime in each compiler container and tests a writable
  temporary copy of the patched source, with the checkout kept read-only. Nimble
  may write dependency-path files or change its configuration during testing.

Native tests do not replace the Docker build and runtime tests. Open a pull
request or run a non-publishing build to test the exact Linux toolchain.

</details>

## License

Licensed under [AGPL-3.0](LICENSE), like upstream Nitter.
