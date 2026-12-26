"""Align the mv12star build pins and Dockerfile patch with an upstream update."""

import json
import re
import sys
from pathlib import Path
from urllib.request import urlopen


def resolve(image, tag):
    repo = image if "/" in image else "library/" + image
    with urlopen(f"https://hub.docker.com/v2/repositories/{repo}/tags/{tag}", timeout=30) as response:
        digest = json.load(response)["digest"]
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        raise ValueError(f"Invalid digest for {image}:{tag}")
    if re.fullmatch(r"\d+\.\d+", tag):
        # The manifest requires an exact release, even for floating minor tags.
        with urlopen(f"https://hub.docker.com/v2/repositories/{repo}/tags?name={tag}.", timeout=30) as response:
            tags = json.load(response)["results"]
        for release in tags:
            if release["digest"] == digest and re.fullmatch(re.escape(tag) + r"\.\d+", release["name"]):
                return release["name"], digest
        raise ValueError(f"No matching patch release for {image}:{tag}")
    return tag, digest


def update(previous, current, manifest, patch, lookup=resolve):
    changed = False
    for key in ("mv12star", "alpine"):
        pin = manifest["images"][key]
        image = pin["image"]
        pattern = rf"^FROM (?:--platform=\S+ )?{re.escape(image)}:([^\s]+)"
        old, new = [re.findall(pattern, source, re.M) for source in (previous, current)]
        if len(old) != 1 or len(new) != 1:
            raise ValueError(f"Expected one FROM for {image} in each Dockerfile")
        if old == new:
            continue
        tag = new[0]
        if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?(?:-[\w.-]+)?", tag):
            raise ValueError(f"Unsupported upstream tag: {tag}")
        # A floating minor tag should retain a matching immutable patch pin.
        if tag != pin["tag"] and not pin["tag"].startswith(tag + "."):
            version, digest = lookup(image, tag)
            pin.update(tag=version, digest=digest)
        patch, count = re.subn(
            r"^-" + pattern[1:], lambda m: m[0].removesuffix(m[1]) + tag, patch, flags=re.M
        )
        if count != 1:
            raise ValueError(f"Missing or ambiguous Dockerfile patch for {image}")
        changed = True
    return changed, patch


if __name__ == "__main__":
    config = Path("build-tools.json")
    manifest = json.loads(config.read_text())
    patch = Path("patches-mv12star/docker-build.patch")
    changed, content = update(sys.stdin.read(), Path(sys.argv[1]).read_text(), manifest, patch.read_text())
    if changed:
        config.write_text(json.dumps(manifest, indent=2) + "\n")
        patch.write_text(content)
    print("true" if changed else "false")
