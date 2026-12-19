"""Exercise run.sh selection without building or touching real devices."""

import fcntl
import json
import os
import pty
import select
import struct
import termios
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class RunDestinationsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        shutil.copy2(Path(__file__).resolve().parents[1] / "run.sh", self.root / "run.sh")
        (self.root / ".run-last-destination").write_text("phone-1")
        (self.root / "scripts").mkdir()
        shutil.copy2(Path(__file__).resolve().parents[1] / "scripts/destinations.py", self.root / "scripts")
        shutil.copy2(Path(__file__).resolve().parents[1] / "scripts/development_team.py", self.root / "scripts")
        self.mock("security", """
import sys
from pathlib import Path
for team in Path('teams.txt').read_text().splitlines():
    if sys.argv[1] == "find-identity":
        print(team * 4, '"Apple Development: Test"')
    else:
        print("-----BEGIN CERTIFICATE-----", team, "-----END CERTIFICATE-----")
""")
        self.mock("openssl", """
import sys
team = sys.stdin.read().split()[2]
print("SHA1 Fingerprint=" + team * 4)
print("    organizationalUnitName    = " + team)
""")
        (self.root / "teams.txt").write_text("")
        (self.root / "sim.json").write_text(json.dumps({"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4": [
                {"udid": "sim-1", "name": "Test iPhone Simulator", "isAvailable": True}],
            "com.apple.CoreSimulator.SimRuntime.watchOS-26-5": [
                {"udid": "watch-1", "name": "Test Apple Watch", "isAvailable": True}],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-4": [
                {"udid": "too-old", "name": "Old iPhone", "isAvailable": True}],
        }}))
        (self.root / "physical.json").write_text(json.dumps({"result": {"devices": [
            {"hardwareProperties": {"platform": "iOS", "udid": udid, "reality": "physical"},
             "deviceProperties": {"name": "Test iPhone", "osVersionNumber": "26.5"},
             "connectionProperties": {"pairingState": "paired", "tunnelState": state}}
            for udid, state in [("phone-1", "connected"), ("unavailable-phone", "disconnected")]
        ]}}))
        self.mock("xcodegen", """
from pathlib import Path
Path('Teika.xcodeproj').mkdir(exist_ok=True)
Path('Teika.xcodeproj/project.pbxproj').write_text('SWIFT_ACTIVE_COMPILATION_CONDITIONS')
""")
        self.mock("xcodebuild", """
import json
from pathlib import Path
import sys
args = sys.argv[1:]
scheme = args[args.index('-scheme') + 1]
assert 'build' in args
print('Mock Xcode build output')
Path('build-args.json').write_text(json.dumps(args))
products = Path(args[args.index('-derivedDataPath') + 1]) / 'Build/Products'
for sdk in ['iphoneos', 'iphonesimulator', 'watchos', 'watchsimulator']:
    (products / f'Debug-{sdk}' / f'{scheme}.app').mkdir(parents=True, exist_ok=True)
""")
        self.mock("xcrun", """
import json
import sys
from pathlib import Path
if sys.argv[1:4] == ['simctl', 'list', 'devices']:
    print(Path('sim.json').read_text())
    sys.exit()
if sys.argv[1:3] == ['xcdevice', 'list']:
    print(json.dumps([{'identifier': 'wifi-1', 'platform': 'com.apple.platform.iphoneos',
                       'available': True, 'simulator': False, 'name': 'Wireless phone',
                       'operatingSystemVersion': '27.2 (build)'}]))
    sys.exit()
if sys.argv[1:4] == ['devicectl', 'list', 'devices']:
    Path(sys.argv[sys.argv.index('--json-output') + 1]).write_text(Path('physical.json').read_text())
    sys.exit()
with open('launch-args.jsonl', 'a') as log:
    log.write(json.dumps(sys.argv[1:]) + '\\n')
""")
        self.mock("open", "")
        (self.bin / "xcbeautify").write_text("#!/bin/sh\ncat\n")
        (self.bin / "xcbeautify").chmod(0o755)

    def mock(self, name, source):
        path = self.bin / name
        path.write_text(f"#!{shutil.which('python3')}\n{source}")
        path.chmod(0o755)

    def run_app(self, *arguments, team="TESTTEAM"):
        env = dict(os.environ, HOME=str(self.root), PATH=f"{self.bin}:{os.environ['PATH']}",
                   TEIKA_DEVELOPMENT_TEAM=team)
        return subprocess.run(
            ["bash", str(self.root / "run.sh"), "app", *arguments],
            env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=15,
        )

    def assert_selected(self, query, scheme, destination, bundle):
        result = self.run_app(*([query] if query else []))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        args = json.loads((self.root / "build-args.json").read_text())
        self.assertEqual(args[args.index("-scheme") + 1], scheme)
        expected = "generic/platform=iOS" if destination == "phone-1" else f"id={destination}"
        self.assertEqual(args[args.index("-destination") + 1], expected)
        if destination == "phone-1":
            launches = (self.root / "launch-args.jsonl").read_text().splitlines()
            for line in launches:
                command = json.loads(line)
                self.assertEqual(command[command.index("--device") + 1], destination)
        cache = Path(args[args.index("-derivedDataPath") + 1])
        self.assertEqual(cache.parent, self.root / "Library/Caches/Teika")
        self.assertIn("Mock Xcode build output", (cache / f"{scheme}-build.log").read_text())
        self.assertIn(bundle, (self.root / "launch-args.jsonl").read_text())

    def test_narrow_picker_scrolls_and_refreshes_wireless_devices(self):
        master, slave = pty.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 6, 24, 0, 0))
        env = dict(os.environ, HOME=str(self.root), PATH=f"{self.bin}:{os.environ['PATH']}")
        with subprocess.Popen(["bash", "run.sh", "app"], cwd=self.root, env=env,
                              stdin=slave, stdout=slave, stderr=slave) as proc:
            def frames(count):
                output = b""
                while output.count(b"\x1b[?7h") < count:
                    self.assertTrue(select.select([master], [], [], 5)[0], output)
                    output += os.read(master, 8192)
                for frame in output.split(b"\x1b[?7l")[1:]:
                    self.assertEqual(frame.count("▸".encode()), 1)
                    self.assertEqual(frame.count(b"\x1b[K"), 2)
                return output

            try:
                frames(1)
                os.write(master, b"\x1b[B" * 6)
                self.assertEqual(frames(6).count(b"\x1b[2A"), 6)
                os.write(master, b"r")
                self.assertIn(b"Wireless phone", frames(1))
                os.write(master, b"q")
                self.assertEqual(proc.wait(timeout=3), 1)
                self.assertTrue(termios.tcgetattr(slave)[3] & termios.ECHO)
            finally:
                if proc.poll() is None:
                    proc.kill()

    @unittest.skipUnless(os.uname().sysname == "Darwin", "macOS iCloud placeholders")
    def test_offloaded_input_exits_before_xcode(self):
        self.mock("find", "print('teika/PrivacyInfo.xcprivacy')")
        self.mock("brctl", "from pathlib import Path; Path('requested').touch()")
        self.mock("sleep", "")
        result = self.run_app("phone-1")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((self.root / "requested").exists())
        self.assertIn("PrivacyInfo.xcprivacy", result.stderr)
        self.assertFalse((self.root / "build-args.json").exists())

    def test_remembered_phone_uses_ios_scheme(self):
        self.assert_selected(None, "Teika", "phone-1", "com.gustavscirulis.teika")

    def test_remembered_booted_simulator_never_requires_signing(self):
        (self.root / ".run-last-destination").write_text("sim-1")
        path = self.root / "physical.json"
        data = json.loads(path.read_text())
        data["result"]["devices"].append({
            "hardwareProperties": {"platform": "iOS", "udid": "sim-1", "reality": "simulated"},
            "deviceProperties": {"name": "Test iPhone Simulator", "osVersionNumber": "27.2"},
            "connectionProperties": {"pairingState": "paired", "tunnelState": "connected"},
        })
        path.write_text(json.dumps(data))
        result = self.run_app(team="")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Found 3 destination(s)", result.stdout)
        args = json.loads((self.root / "build-args.json").read_text())
        self.assertIn("id=sim-1", args)
        self.assertNotIn("-allowProvisioningUpdates", args)
        self.assertIn('["simctl", "launch", "sim-1"', (self.root / "launch-args.jsonl").read_text())

    def test_real_phone_still_requires_signing(self):
        result = self.run_app("phone-1", team="")
        self.assertIn("Set TEIKA_DEVELOPMENT_TEAM", result.stderr)
        self.assertFalse((self.root / "build-args.json").exists())

    def test_explicit_phone_uses_ios_scheme(self):
        self.assert_selected("phone-1", "Teika", "phone-1", "com.gustavscirulis.teika")

    def test_single_team_is_used_for_phone(self):
        (self.root / "teams.txt").write_text("AAAAAAAAAA")
        result = self.run_app("phone-1", team="")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        args = json.loads((self.root / "build-args.json").read_text())
        self.assertIn("DEVELOPMENT_TEAM=AAAAAAAAAA", args)

    def test_multiple_teams_require_explicit_choice(self):
        (self.root / "teams.txt").write_text("AAAAAAAAAA\nBBBBBBBBBB")
        self.assertIn("Set TEIKA_DEVELOPMENT_TEAM", self.run_app("phone-1", team="").stderr)
        self.assertEqual(self.run_app("phone-1", team="BBBBBBBBBB").returncode, 0)
        args = json.loads((self.root / "build-args.json").read_text())
        self.assertIn("DEVELOPMENT_TEAM=BBBBBBBBBB", args)

    def test_watch_simulator_uses_watch_scheme(self):
        self.assert_selected("watch-1", "TeikaWatch", "watch-1", "com.gustavscirulis.teika.watchkitapp")

    def test_simulator_survives_device_discovery_failure(self):
        (self.root / "physical.json").write_text("invalid")
        self.assert_selected("sim-1", "Teika", "sim-1", "com.gustavscirulis.teika")

    def test_phone_survives_simulator_discovery_failure(self):
        (self.root / "sim.json").write_text("invalid")
        self.assert_selected("phone-1", "Teika", "phone-1", "com.gustavscirulis.teika")

    def test_runtime_below_minimum_is_rejected(self):
        self.assertIn("No destination matched", self.run_app("too-old").stderr)

    def test_unavailable_destination_is_rejected_before_building(self):
        result = self.run_app("unavailable-phone")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No destination matched", result.stderr)
        self.assertFalse((self.root / "build-args.json").exists())


if __name__ == "__main__":
    unittest.main()
