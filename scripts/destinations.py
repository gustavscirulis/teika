"""List local run targets without opening the project or resolving Swift packages."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def simulators():
    data = subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"], timeout=10)
    for runtime, devices in json.loads(data)["devices"].items():
        match = re.search(r"\.(iOS|watchOS)-(\d+)-(\d+)", runtime)
        if not match:
            continue
        platform, major, minor = match.groups()
        for device in devices:
            if device.get("isAvailable"):
                yield platform, "sim", device["udid"], f"{major}.{minor}", device["name"]


def physical_devices():
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "devices.json"
        subprocess.run(["xcrun", "devicectl", "list", "devices", "--timeout", "5",
                        "--json-output", str(path)], stdout=subprocess.DEVNULL,
                       check=True, timeout=10)
        for device in json.loads(path.read_text())["result"]["devices"]:
            connection = device["connectionProperties"]
            if connection.get("pairingState") != "paired" or connection.get("tunnelState") not in (
                    "connected", "available"):
                continue
            hardware = device["hardwareProperties"]
            # CoreDevice also lists booted simulators as connected and paired.
            # Only simctl should supply those IDs, even when its query fails.
            if hardware.get("reality") != "physical":
                continue
            props = device["deviceProperties"]
            if hardware.get("udid") and props.get("name"):
                yield (hardware["platform"], "device", hardware["udid"],
                       props.get("osVersionNumber", ""), props["name"])


def network_devices():
    # A longer Xcode scan can find wireless devices before CoreDevice has
    # established a tunnel. Only request it on explicit refresh.
    data = subprocess.check_output(["xcrun", "xcdevice", "list", "--timeout=6"], timeout=10)
    platforms = {"com.apple.platform.iphoneos": "iOS", "com.apple.platform.watchos": "watchOS"}
    for device in json.loads(data):
        platform = platforms.get(device.get("platform"))
        if platform and not device.get("simulator") and device.get("available"):
            version = device["operatingSystemVersion"].split(" ")[0]
            yield platform, "device", device["identifier"], version, device["name"]


def discover(source):
    try:
        return list(source())
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError) as error:
        print(f"Could not list {source.__name__.replace('_', ' ')}: {error}", file=sys.stderr)
        return []


if __name__ == "__main__":
    # Match the app deployment targets in project.yml. A failure in one inventory
    # must not hide the other inventory.
    minimum = {"iOS": (26, 5), "watchOS": (26, 0)}
    sources = [simulators, physical_devices]
    if "--refresh" in sys.argv:
        sources.append(network_devices)
    with ThreadPoolExecutor(max_workers=len(sources)) as pool:
        inventories = list(pool.map(discover, sources))
    # Prefer simctl for simulator IDs, including on versions of CoreDevice
    # that expose the same identifier in both inventories.
    targets = {}
    for rows in inventories:
        for platform, kind, udid, version, name in rows:
            match = re.match(r"(\d+)\.(\d+)", version)
            if platform not in minimum or not match or tuple(map(int, match.groups())) < minimum[platform]:
                continue
            targets.setdefault(udid, (platform, kind, udid, version, " ".join(name.split())))
    for row in sorted(targets.values(), key=lambda row: (row[1], row[0])):
        print(*row, sep="\t")
