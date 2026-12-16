"""Download a verified Linux package for the current machine."""

import hashlib
import json
import platform
import sys
from pathlib import Path
from urllib.request import urlopen


def download(destination, package_type):
    machine = platform.machine()
    arch = {"x86_64": "x64", "aarch64": "arm64"}.get(machine)
    if not arch:
        sys.exit(f"Unsupported RSCode architecture: {machine}")

    with urlopen("https://api.github.com/repos/rokartur/rscode/releases/latest", timeout=30) as response:
        release = json.load(response)
    version = release["tag_name"].removeprefix("v")
    name = f"RSCode-{version}-linux-{arch}.{package_type}"
    asset = next((item for item in release["assets"] if item["name"] == name), None)
    if not asset or not asset.get("digest"):
        sys.exit(f"No verified RSCode release found for {name}")

    digest = hashlib.sha256()
    with urlopen(asset["browser_download_url"], timeout=90) as response, destination.open("xb") as output:
        while chunk := response.read(1024 * 1024):
            digest.update(chunk)
            output.write(chunk)
    if asset["digest"] != "sha256:" + digest.hexdigest():
        sys.exit(f"Checksum mismatch for {name}")


if __name__ == "__main__":
    download(Path(sys.argv[1]), sys.argv[2])
