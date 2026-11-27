#!/usr/bin/env python3
"""Installer regression tests. Every Apple CLI is mocked; no phone is contacted."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TEAM = "TESTTEAM01"
BUNDLE = "com.example.gateworktime.test"
DEVICE = "MOCK-IPHONE-001"
FLAGS = ["--team", TEAM, "--bundle-id", BUNDLE]

MOCK = r'''#!/usr/bin/env python3
import datetime as dt
import json
import os
from pathlib import Path
import plistlib
import shutil
import sys
name = Path(sys.argv[0]).name
args = sys.argv[1:]
state = Path(os.environ["MOCK_STATE"])
mode = os.environ.get("MOCK_MODE", "ok")
with (state / "calls.jsonl").open("a") as f:
    f.write(json.dumps([name] + args) + "\n")
def option(key):
    return args[args.index(key) + 1]
def dump(path, data):
    with Path(path).open("wb") as f: plistlib.dump(data, f)
if name == "uname": print("Darwin")
elif name == "xcode-select": print("/Applications/MockXcode.app/Contents/Developer")
elif name == "xcodebuild":
    if args == ["-version"]:
        print("Xcode " + ("14.0" if mode == "old-xcode" else "16.0"))
        print("Build version MOCK")
    elif mode == "build-fail":
        print("MOCK BUILD FAILED"); sys.exit(65)
    else:
        team = next(x.split("=",1)[1] for x in args if x.startswith("DEVELOPMENT_TEAM="))
        bundle = next(x.split("=",1)[1] for x in args if x.startswith("PRODUCT_BUNDLE_IDENTIFIER="))
        device = option("-destination").split("=",1)[1]
        app = Path(option("-derivedDataPath")) / "Build/Products/Debug-iphoneos/GateWorktimeIOS.app"
        app.mkdir(parents=True, exist_ok=True)
        signed = {"application-identifier": team + "." + bundle, "com.apple.developer.team-identifier": team, "get-task-allow": True}
        profile = {"TeamIdentifier": [team], "ApplicationIdentifierPrefix": [team], "ProvisionedDevices": [device], "ExpirationDate": dt.datetime(2099,1,1), "Entitlements": signed.copy()}
        if mode == "wrong-team": profile["TeamIdentifier"] = ["OTHERTEAM1"]
        if mode == "wrong-device": profile["ProvisionedDevices"] = ["MOCK-OTHER-PHONE"]
        if mode == "wrong-bundle": profile["Entitlements"]["application-identifier"] = team + ".com.example.other"
        if mode == "expired": profile["ExpirationDate"] = dt.datetime(2000,1,1)
        dump(app / "Info.plist", {"CFBundleIdentifier": bundle})
        dump(app / "embedded.mobileprovision", profile)
        dump(app / "mock-entitlements.plist", signed)
        (app / "mock-signature.txt").write_text("TeamIdentifier="+team+"\nIdentifier="+bundle+"\n")
        print("** BUILD SUCCEEDED **")
elif name == "xcrun":
    if args[:1] == ["--find"]: print("/mock/" + args[1])
    elif args[:1] == ["--sdk"]: print("16.0" if mode == "old-sdk" else "18.0")
    elif args[:3] == ["devicectl", "list", "devices"]:
        shutil.copyfile(state / "devices.json", option("--json-output"))
    elif args[:4] == ["devicectl", "device", "install", "app"]:
        if mode == "install-fail": print("MOCK INSTALL FAILED"); sys.exit(1)
        Path(option("--json-output")).write_text('{"info":{"outcome":"success"}}')
        print("MOCK INSTALL OK")
    elif args[:4] == ["devicectl", "device", "process", "launch"]:
        if mode == "launch-fail": print("MOCK LAUNCH FAILED"); sys.exit(1)
        Path(option("--json-output")).write_text('{"info":{"outcome":"success"}}')
        print("MOCK LAUNCH OK")
    else: sys.exit("Unexpected xcrun invocation: " + repr(args))
elif name == "codesign":
    app = Path(args[-1])
    if "--verify" in args:
        if mode == "signature-fail": print("MOCK INVALID SIGNATURE"); sys.exit(1)
        print("MOCK SIGNATURE OK")
    elif "--entitlements" in args:
        assert option("--entitlements") == "-" and "--xml" in args
        sys.stdout.buffer.write((app / "mock-entitlements.plist").read_bytes())
    else: print((app / "mock-signature.txt").read_text(), file=sys.stderr)
elif name == "security": shutil.copyfile(option("-i"), option("-o"))
else: sys.exit("Unexpected mock: " + name)
'''


def device(number=1, legacy=True, **changes):
    fields = {"deviceType": "iPhone", "reality": "physical", "udid": "MOCK-IPHONE-%03d" % number,
              "name": "Example iPhone", "osVersionNumber": "18.0",
              "tunnelState": "connected", "pairingState": "paired",
              "developerModeStatus": "enabled"}
    fields.update(changes)
    hardware = {key: fields[key] for key in ("deviceType", "reality", "udid")}
    software = {"osVersionNumber": fields["osVersionNumber"]}
    state = {key: fields[key] for key in ("name", "developerModeStatus")}
    connection = {key: fields[key] for key in ("tunnelState", "pairingState")}
    if legacy:
        return {"identifier": "MOCK-CORE-%03d" % number, "hardwareProperties": hardware,
                "deviceProperties": dict(software, **state), "connectionProperties": connection}
    connection["state"] = connection.pop("tunnelState")
    return {"identifier": "MOCK-CORE-%03d" % number, "properties": {
        "hardware": hardware, "software": software, "state": state, "connection": connection}}


def main():
    checks = 0
    with tempfile.TemporaryDirectory(prefix="gateworktime-installer-test-") as temp:
        temp = Path(temp)
        bin_dir = temp / "bin"
        bin_dir.mkdir()
        common = bin_dir / "mock_tool.py"
        common.write_text(MOCK)
        common.chmod(0o755)
        for tool in ("uname", "xcode-select", "xcodebuild", "xcrun", "codesign", "security"):
            (bin_dir / tool).symlink_to(common)

        def fixture(name, devices=None):
            base = temp / name
            repo = base / "repo"
            state = base / "state"
            (repo / "scripts").mkdir(parents=True)
            (repo / "GateWorktimeIOS.xcodeproj").mkdir()
            state.mkdir()
            shutil.copy2(ROOT / "install-on-iphone.sh", repo)
            shutil.copy2(ROOT / "scripts/install_support.py", repo / "scripts")
            for script in ("run-tests.sh", "run-store-tests.sh"):
                target = repo / script
                target.write_text('#!/bin/bash\nset -e\nprintf "MOCK CORE/STORE TEST PASS\\n"\n')
                target.chmod(0o755)
            (state / "devices.json").write_text(json.dumps({"info": {"outcome": "success"}, "result": {"devices": devices if devices is not None else [device()]}}))
            return repo, state

        def run(pair, flags=(), mode="ok", code=0):
            repo, state = pair
            env = os.environ.copy()
            env.update(PATH=str(bin_dir) + os.pathsep + env["PATH"], MOCK_STATE=str(state), MOCK_MODE=mode)
            proc = subprocess.run(["/bin/bash", str(repo / "install-on-iphone.sh")] + list(flags), env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            assert (proc.returncode == 0) == (code == 0), "%s: exit %s\n%s" % (repo.parent.name, proc.returncode, proc.stdout)
            return proc.stdout

        def calls(pair):
            path = pair[1] / "calls.jsonl"
            return [json.loads(x) for x in path.read_text().splitlines()] if path.exists() else []

        def installs(pair):
            return [c for c in calls(pair) if c[:5] == ["xcrun", "devicectl", "device", "install", "app"]]

        def launches(pair):
            return [c for c in calls(pair) if c[:5] == ["xcrun", "devicectl", "device", "process", "launch"]]

        def passed(message):
            nonlocal checks
            checks += 1
            print("PASS %s" % message, flush=True)

        pair = fixture("help")
        assert "Usage:" in run(pair, ["--help"])
        assert calls(pair) == []
        passed("help needs no Apple tools or device")
        pair = fixture("no-config")
        assert "First run requires" in run(pair, ["--check"], code=1)
        assert installs(pair) == []
        passed("missing configuration stops before device selection/install")
        pair = fixture("check")
        assert "CHECK PASS:" in run(pair, FLAGS + ["--check"])
        assert not (pair[0] / ".local-install.env").exists()
        assert not (pair[0] / ".build").exists()
        assert installs(pair) == [] and launches(pair) == []
        passed("check selects one connected iPhone with no build/install/config write")
        pair = fixture("multiple", [device(), device(2)])
        assert "found 2" in run(pair, FLAGS + ["--check"], code=1)
        assert installs(pair) == []
        passed("multiple iPhones require explicit choice")
        assert "device=MOCK-IPHONE-002" in run(pair, FLAGS + ["--device", "MOCK-IPHONE-002", "--check"])
        passed("explicit device resolves multiple-device choice")
        pair = fixture("new-schema", [device(legacy=False)])
        assert "CHECK PASS:" in run(pair, FLAGS + ["--check"])
        passed("new properties and legacy device JSON both parse")
        pair = fixture("ignore-simulator", [device(), device(2, reality="simulated")])
        assert "device=MOCK-IPHONE-001" in run(pair, FLAGS + ["--check"])
        passed("connected simulator does not count as an eligible iPhone")
        pair = fixture("simulator-only", [device(reality="simulated")])
        run(pair, FLAGS + ["--check"], code=1)
        assert installs(pair) == []
        passed("simulator-only discovery stops without installation")
        label_trap = device()
        label_trap["propertyDisplayNames"] = {"deviceType": "Wrong label", "udid": "Wrong label", "tunnelState": "disconnected"}
        label_trap["_deprecationNotice"] = {"name": "Wrong label", "osVersionNumber": "1.0"}
        pair = fixture("display-labels", [label_trap])
        assert "device=MOCK-IPHONE-001" in run(pair, FLAGS + ["--check"])
        passed("display labels and deprecation notices never override device fields")
        for label, devices in (("no-device", []), ("offline", [device(tunnelState="disconnected")]), ("old-ios", [device(osVersionNumber="16.7")]), ("developer-disabled", [device(developerModeStatus="disabled")]), ("unpaired", [device(pairingState="unpaired")])):
            pair = fixture(label, devices)
            run(pair, FLAGS + ["--check"], code=1)
            assert installs(pair) == []
            passed(label + " stops without installation")
        for label in ("old-xcode", "old-sdk", "build-fail", "signature-fail", "wrong-team", "wrong-device", "wrong-bundle", "expired"):
            pair = fixture(label)
            run(pair, FLAGS, mode=label, code=1)
            assert installs(pair) == [] and launches(pair) == []
            passed(label + " stops without installation")
        pair = fixture("happy-path")
        output = run(pair, FLAGS)
        assert "SIGNING PASS:" in output and "INSTALL PASS:" in output
        assert len(installs(pair)) == len(launches(pair)) == 1
        first_config = (pair[0] / ".local-install.env").read_bytes()
        assert "BUNDLE_ID=" + BUNDLE in first_config.decode()
        assert ((pair[0] / ".local-install.env").stat().st_mode & 0o777) == 0o600
        assert "--terminate-existing" in launches(pair)[0]
        passed("own identity flows through build/profile/install/launch and private config")
        output = run(pair)
        assert "INSTALL PASS:" in output
        assert (pair[0] / ".local-install.env").read_bytes() == first_config
        assert len(installs(pair)) == len(launches(pair)) == 2
        assert not any("uninstall" in call for call in calls(pair))
        passed("renewal reuses saved team/bundle/device and never uninstalls")
        run(pair, ["--bundle-id", "com.example.deliberatelydifferent"], code=1)
        assert len(installs(pair)) == 2
        passed("saved identity changes stop before build/install")
        pair = fixture("malicious-config")
        marker = pair[0] / "SHOULD_NOT_EXIST"
        (pair[0] / ".local-install.env").write_text("TEAM_ID=$(touch " + str(marker) + ")\n")
        run(pair, FLAGS, code=1)
        assert not marker.exists() and installs(pair) == []
        passed("configuration is inert data, never shell-executed")
        pair = fixture("install-fail")
        run(pair, FLAGS, mode="install-fail", code=1)
        assert len(installs(pair)) == 1 and launches(pair) == []
        passed("install failure does not attempt launch")
        pair = fixture("launch-fail")
        assert "INSTALL PASS:" not in run(pair, FLAGS, mode="launch-fail", code=1)
        passed("launch failure is reported as failure, not installation success")
    print("PASS %d installer checks: mocked tools only; no physical device accessed" % checks)


if __name__ == "__main__":
    main()
