import assert from 'node:assert/strict';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const platformDigest = `sha256:${'c'.repeat(64)}`;

function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(), 'nitter-tools-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  mkdirSync(join(directory, 'scripts'));
  copyFileSync(join(root, 'scripts/build-tools.sh'), join(directory, 'scripts/build-tools.sh'));
  copyFileSync(join(root, 'build-tools.json'), join(directory, 'build-tools.json'));
  const log = join(directory, 'commands.log');
  writeFileSync(join(directory, 'crane'), `#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$CRANE_LOG"
case "$1" in
  digest)
    if [[ "\${BAD_DIGEST:-false}" == true ]]; then echo invalid
    elif [[ "\${MISMATCH:-false}" == true && "$2" != --platform ]]; then echo "sha256:${'d'.repeat(64)}"
    else echo "${platformDigest}"; fi ;;
  copy)
    if [[ "\${FAIL_COPY:-false}" == true ]]; then echo "Copy failed" >&2; exit 1; fi ;;
  *) exit 1 ;;
esac
`, { mode: 0o755 });
  return {
    directory,
    manifest: JSON.parse(readFileSync(join(directory, 'build-tools.json'), 'utf8')),
    run(args, env = {}) {
      return spawnSync('bash', [join(directory, 'scripts/build-tools.sh'), ...args], {
        encoding: 'utf8',
        env: { ...process.env, PATH: `${directory}:${process.env.PATH}`, CRANE_LOG: log, ...env },
      });
    },
    commands() {
      return readFileSync(log, 'utf8').trim().split('\n');
    },
    save(manifest) {
      writeFileSync(join(directory, 'build-tools.json'), JSON.stringify(manifest, null, 2));
    },
  };
}

test('upstream mode resolves pinned amd64 images without publishing', (t) => {
  const f = fixture(t);
  const result = f.run(['resolve', 'upstream']);
  assert.equal(result.status, 0, result.stderr);
  const images = JSON.parse(result.stdout);
  for (const [name, image] of Object.entries(f.manifest.images)) {
    assert.equal(images[name], `${image.image}:${image.tag}@${platformDigest}`);
    assert.ok(f.commands().includes(`digest --platform linux/amd64 ${image.image}:${image.tag}@${image.digest}`));
  }
  assert.ok(f.commands().every((command) => command.startsWith('digest ')));
});

test('mirror mode verifies platform digests and returns immutable GHCR references', (t) => {
  const f = fixture(t);
  const result = f.run(['resolve', 'mirror']);
  assert.equal(result.status, 0, result.stderr);
  const images = JSON.parse(result.stdout);
  for (const [name, image] of Object.entries(f.manifest.images)) {
    assert.equal(images[name], `${image.mirror}:${image.tag}@${platformDigest}`);
    assert.ok(f.commands().includes(`copy --platform linux/amd64 ${image.image}:${image.tag}@${image.digest} ${image.mirror}:${image.tag}`));
    assert.ok(f.commands().includes(`digest ${image.mirror}:${image.tag}`));
  }
});

for (const [env, message] of [
  [{ MISMATCH: 'true' }, /Mirror digest mismatch/],
  [{ BAD_DIGEST: 'true' }, /Invalid linux\/amd64 digest/],
  [{ FAIL_COPY: 'true' }, /Copy failed/],
]) {
  test(`resolution fails explicitly on ${Object.keys(env)[0]}`, (t) => {
    const result = fixture(t).run(['resolve', 'mirror'], env);
    assert.notEqual(result.status, 0);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, message);
  });
}

test('a manifest version bump changes the consumed image without changing patches', (t) => {
  const f = fixture(t);
  f.manifest.images.nim.tag = '2.2.8-alpine-regular';
  f.manifest.images.nim.digest = `sha256:${'b'.repeat(64)}`;
  f.save(f.manifest);
  const result = f.run(['image', 'nim']);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), `nimlang/nim:2.2.8-alpine-regular@sha256:${'b'.repeat(64)}`);
});

test('floating tool versions and invalid image pins are rejected', (t) => {
  const f = fixture(t);
  for (const mutate of [
    (manifest) => { manifest.go = 'stable'; },
    (manifest) => { manifest.images.buildkit.tag = 'buildx-stable-1'; },
    (manifest) => { manifest.images.nim.digest = ''; },
  ]) {
    const manifest = structuredClone(f.manifest);
    mutate(manifest);
    f.save(manifest);
    const result = f.run(['config']);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Invalid build tool manifest/);
  }
});

test('Renovate extracts every managed image and tool from the manifest', () => {
  const config = JSON.parse(readFileSync(join(root, 'renovate.json'), 'utf8'));
  const manifest = readFileSync(join(root, 'build-tools.json'), 'utf8');
  const dependencies = config.customManagers.flatMap((manager) =>
    manager.matchStrings.flatMap((pattern) =>
      [...manifest.matchAll(new RegExp(pattern, 'g'))].map((match) => ({
        name: match.groups.depName ?? manager.depNameTemplate,
        version: match.groups.currentValue,
        digest: match.groups.currentDigest,
      })),
    ),
  );
  const tools = JSON.parse(manifest);
  const expected = [
    ...Object.values(tools.images).map((image) => ({
      name: image.image, version: image.tag, digest: image.digest,
    })),
    { name: 'go', version: tools.go, digest: undefined },
    { name: 'docker/buildx', version: tools.buildx, digest: undefined },
    { name: 'google/go-containerregistry', version: tools.crane, digest: undefined },
  ];
  assert.deepEqual(dependencies, expected);
});

for (const manager of ['apk', 'apt-get']) {
  test(`compiler tests prepare PCRE and writable sources with ${manager}`, (t) => {
    const f = fixture(t);
    const source = join(f.directory, 'source');
    const copy = join(f.directory, 'test-source');
    mkdirSync(source);
    writeFileSync(join(source, '.git'), 'gitdir: ../unavailable-submodule-metadata\n');
    writeFileSync(join(source, 'config.nims'), '# original config\n');
    for (const command of ['cp', 'rm']) {
      symlinkSync(`/bin/${command}`, join(f.directory, command));
    }
    writeFileSync(join(f.directory, manager), `#!/bin/sh
set -eu
echo "${manager} $*" >> "$COMMAND_LOG"
case "$*" in
  "add --no-cache pcre"|"install -y --no-install-recommends libpcre3")
    echo installed > "$PCRE_READY" ;;
  update) ;;
  *) exit 1 ;;
esac
`, { mode: 0o755 });
    writeFileSync(join(f.directory, 'nimble'), `#!/bin/sh
set -eu
test -f "$PCRE_READY"
test "$PWD" != "$ORIGINAL_SOURCE"
test ! -e .git
case "$1" in
  install)
    echo generated > nimble.paths
    echo modified >> config.nims ;;
  c)
    test -f nimble.paths
    echo "Customization tests executed" ;;
  *) exit 1 ;;
esac
`, { mode: 0o755 });
    const workflow = readFileSync(join(root, '.github/workflows/docker-image.yml'), 'utf8');
    const script = workflow.match(/sh -ec '([\s\S]*?)'/)?.[1];
    assert.ok(script, 'Missing customization-test container command');
    const result = spawnSync('/bin/sh', ['-ec', script.replaceAll('/tmp/nitter-test-source', copy)], {
      cwd: source,
      encoding: 'utf8',
      env: {
        ...process.env,
        PATH: f.directory,
        ORIGINAL_SOURCE: source,
        PCRE_READY: join(f.directory, 'pcre-ready'),
        COMMAND_LOG: join(f.directory, 'packages.log'),
      },
    });
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /Customization tests executed/);
    assert.equal(readFileSync(join(source, 'config.nims'), 'utf8'), '# original config\n');
    assert.equal(existsSync(join(source, 'nimble.paths')), false);
  });
}

function mockSmokeDocker(directory) {
  writeFileSync(join(directory, 'docker'), `#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$DOCKER_LOG"
case "$1 $2" in
  "network create"|"run -d") echo container-id ;;
  "network rm"|"container inspect"|"rm -f") ;;
  "exec "*) echo PONG ;;
  "port "*) echo "\${HTTP_ADDRESS:-127.0.0.1:12345}" ;;
  "logs "*) echo "Container diagnostics" ;;
  *) echo "Unexpected Docker arguments: $*" >&2; exit 1 ;;
esac
`, { mode: 0o755 });
}

for (const failHttp of [false, true]) {
  test(`runtime smoke test ${failHttp ? 'fails and cleans up on HTTP errors' : 'checks the application and cleans up'}`, (t) => {
    const f = fixture(t);
    mockSmokeDocker(f.directory);
    writeFileSync(join(f.directory, 'curl'), `#!/usr/bin/env bash
set -euo pipefail
if [[ "$FAIL_HTTP" == true ]]; then echo "HTTP failure" >&2; exit 22; fi
for arg; do url="$arg"; done
echo "$url" >> "$HTTP_LOG"
case "$url" in
  */about) echo '<title>Nitter smoke test</title>' ;;
  */) echo 'Search disabled' ;;
  */css/style.css) echo 'body { color: white; }' ;;
  */favicon-32x32.png) echo image-data ;;
  *) exit 1 ;;
esac
`, { mode: 0o755 });
    const dockerLog = join(f.directory, 'docker.log');
    const httpLog = join(f.directory, 'http.log');
    const result = spawnSync('bash', [
      join(root, 'scripts/smoke-test.sh'), 'local/nitter:test', 'local/redis:test',
    ], {
      encoding: 'utf8',
      env: {
        ...process.env,
        PATH: `${f.directory}:${process.env.PATH}`,
        DOCKER_LOG: dockerLog,
        HTTP_LOG: httpLog,
        FAIL_HTTP: String(failHttp),
      },
    });
    assert.equal(result.status, failHttp ? 22 : 0, result.stderr);
    if (failHttp) {
      assert.match(result.stderr, /Container diagnostics/);
      assert.doesNotMatch(result.stdout, /Runtime smoke test passed/);
    } else {
      assert.match(result.stdout, /Runtime smoke test passed/);
      const endpoints = readFileSync(httpLog, 'utf8');
      assert.match(endpoints, /\/about\n/);
      assert.match(endpoints, /\/css\/style\.css\n/);
      assert.match(endpoints, /\/favicon-32x32\.png\n/);
    }
    const commands = readFileSync(dockerLog, 'utf8');
    assert.match(commands, /rm -f nitter-smoke-[^\n]+-app\n/);
    assert.match(commands, /rm -f nitter-smoke-[^\n]+-redis\n/);
    assert.match(commands, /network rm nitter-smoke-[^\n]+-network\n/);
  });
}

test('runtime smoke test recovers from a startup connection reset with real curl', async (t) => {
  const f = fixture(t);
  mockSmokeDocker(f.directory);
  let aboutAttempts = 0;
  const server = createServer((request, response) => {
    if (request.url === '/about' && ++aboutAttempts === 1) {
      request.socket.resetAndDestroy();
      return;
    }
    const pages = {
      '/about': '<title>Nitter smoke test</title>',
      '/': 'Search disabled',
      '/css/style.css': 'body { color: white; }',
      '/favicon-32x32.png': 'image-data',
    };
    response.writeHead(pages[request.url] ? 200 : 404);
    response.end(pages[request.url] ?? 'Not found');
  });
  t.after(() => new Promise((resolve, reject) => {
    server.close((error) => error ? reject(error) : resolve());
  }));
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  const child = spawn('bash', [
    join(root, 'scripts/smoke-test.sh'), 'local/nitter:test', 'local/redis:test',
  ], {
    env: {
      ...process.env,
      PATH: `${f.directory}:${process.env.PATH}`,
      DOCKER_LOG: join(f.directory, 'docker.log'),
      HTTP_ADDRESS: `127.0.0.1:${address.port}`,
      NO_PROXY: '127.0.0.1',
      no_proxy: '127.0.0.1',
    },
  });
  t.after(() => { if (child.exitCode === null) child.kill(); });
  let stdout = '';
  let stderr = '';
  child.stdout.on('data', (data) => { stdout += data; });
  child.stderr.on('data', (data) => { stderr += data; });
  const [status] = await once(child, 'close');
  assert.equal(status, 0, stderr);
  assert.equal(aboutAttempts, 2);
  assert.match(stderr, /curl: \(56\)/);
  assert.match(stdout, /Runtime smoke test passed/);
});
