#!/usr/bin/env python3
"""Standard-library-only inert config, device selection and signature checks."""
import datetime as dt
import json
import os
from pathlib import Path
import plistlib
import re
import sys
import tempfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(team, bundle, device=""):
    require(re.fullmatch(r"[A-Z0-9]{10}", team), "TEAM_ID must contain 10 uppercase letters/digits")
    require(re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+){2,}", bundle), "BUNDLE_ID must be a unique reverse-DNS identifier, e.g. com.yourname.gateworktime")
    require(not device or re.fullmatch(r"[A-Za-z0-9-]+", device), "DEVICE_ID contains unsupported characters")


def read_config(path):
    values = {}
    if not path.exists():
        return values
    for number, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        require("=" in line, "Invalid local config line %d" % number)
        key, value = line.split("=", 1)
        require(key in ("TEAM_ID", "BUNDLE_ID", "DEVICE_ID") and key not in values, "Unknown/duplicate local config key on line %d" % number)
        require(value == value.strip() and re.fullmatch(r"[A-Za-z0-9.-]*", value), "Local config accepts plain unquoted values only, line %d" % number)
        values[key] = value
    if values.get("TEAM_ID") and values.get("BUNDLE_ID"):
        validate(values["TEAM_ID"], values["BUNDLE_ID"], values.get("DEVICE_ID", ""))
    return values


def device_fields(node):
    """Only merge actual device fields, never display labels or notices."""
    result = {}
    for key in ("hardwareProperties", "deviceProperties", "connectionProperties"):
        if isinstance(node.get(key), dict):
            result.update(node[key])
    properties = node.get("properties", {})
    for key in ("hardware", "software", "state", "connection"):
        fields = properties.get(key, {})
        if isinstance(fields, dict):
            result.update({k: v for k, v in fields.items() if k != "state"})
    connection = properties.get("connection", {})
    if isinstance(connection, dict) and isinstance(connection.get("state"), str):
        result["connectionState"] = connection["state"]
    return result


def choose_device(path, selected):
    payload = json.loads(path.read_text())
    require(payload.get("info", {}).get("outcome", "success") == "success", "devicectl discovery reported failure")
    devices = payload.get("result", {}).get("devices")
    require(isinstance(devices, list), "Unsupported devicectl device-list JSON; update Xcode or inspect discovery result")
    candidates = []
    for raw in devices:
        item = device_fields(raw)
        kind = str(item.get("deviceType", item.get("productType", "")))
        if not (kind.lower() == "iphone" or kind.startswith("iPhone")):
            continue
        if str(item.get("reality", "physical")).lower() != "physical":
            continue
        udid = str(item.get("udid", ""))
        identifier = str(raw.get("identifier", ""))
        connected = item.get("connectionState", item.get("tunnelState")) == "connected"
        state = str(item.get("state", ""))
        if not ("tunnelState" in item or "connectionState" in item):
            connected = state.lower() == "available"
        candidates.append((udid, identifier, item, connected))
    for udid, identifier, item, connected in candidates:
        print("iPhone: %s | %s | iOS %s | %s" % (udid or identifier, item.get("name", "iPhone"), item.get("osVersionNumber", "?"), "connected" if connected else "not connected"), file=sys.stderr)
    matches = [row for row in candidates if row[3] and (not selected or selected in row[:2])]
    require(len(matches) == 1, "Expected exactly one connected iPhone%s; found %d. Connect/unlock it or pass --device UDID explicitly." % ((" matching " + selected) if selected else "", len(matches)))
    udid, _, item, _ = matches[0]
    require(udid, "Selected device has no hardware UDID; pair/unlock it in Xcode")
    require(str(item.get("pairingState", "paired")).lower() == "paired", "Selected iPhone is not paired; trust this Mac and pair in Xcode")
    version = str(item.get("osVersionNumber", ""))
    match = re.match(r"(\d+)", version)
    require(match and int(match.group(1)) >= 17, "Selected iPhone requires iOS 17 or newer")
    require(item.get("developerModeStatus", "enabled") in ("enabled", True), "Enable Developer Mode on selected iPhone, then reconnect")
    return udid


def check_profile(info_path, profile_path, entitlements_path, details_path, team, bundle, device):
    def plist(path):
        with path.open("rb") as handle:
            return plistlib.load(handle)
    info, profile, signed = plist(info_path), plist(profile_path), plist(entitlements_path)
    details = details_path.read_text()
    require(info.get("CFBundleIdentifier") == bundle, "Built app bundle ID differs from requested bundle ID")
    require(re.search(r"^TeamIdentifier=" + re.escape(team) + r"$", details, re.M), "Code signature TeamIdentifier differs from selected team")
    require(re.search(r"^Identifier=" + re.escape(bundle) + r"$", details, re.M), "Code signature Identifier differs from selected bundle")
    require(team in profile.get("TeamIdentifier", []), "Provisioning profile belongs to another team")
    require(device in profile.get("ProvisionedDevices", []), "Provisioning profile does not include selected iPhone UDID")
    expiry = profile.get("ExpirationDate")
    require(isinstance(expiry, dt.datetime), "Provisioning profile has no expiry")
    expiry = expiry.replace(tzinfo=dt.timezone.utc) if expiry.tzinfo is None else expiry
    require(expiry > dt.datetime.now(dt.timezone.utc), "Provisioning profile is expired; renew using your Xcode account")
    allowed = profile.get("Entitlements", {})
    require(allowed.get("get-task-allow") is True, "Expected your development provisioning profile")
    require(allowed.get("com.apple.developer.team-identifier") == team, "Profile entitlement team differs")
    require(signed.get("com.apple.developer.team-identifier") == team, "Signed entitlement team differs")
    prefixes = profile.get("ApplicationIdentifierPrefix", [])
    actual = signed.get("application-identifier", "")
    require(any(actual == prefix + "." + bundle for prefix in prefixes), "Signed application-identifier differs from bundle/profile prefix")
    pattern = allowed.get("application-identifier", "")
    require(actual == pattern or (pattern.endswith(".*") and actual.startswith(pattern[:-1])), "Profile application-identifier does not authorize this app")
    require(signed.get("get-task-allow") is True, "App is not development signed")
    print("SIGNING PASS: team, bundle, selected device and development profile verified; expires " + expiry.strftime("%Y-%m-%d %H:%M:%S UTC"))


def main():
    command, args = sys.argv[1], sys.argv[2:]
    if command == "versions":
        xcode, sdk = args
        require(re.match(r"\d+", xcode) and int(xcode.split(".")[0]) >= 15, "Full Xcode 15+ required")
        require(re.match(r"\d+", sdk) and int(sdk.split(".")[0]) >= 17, "iOS SDK 17+ required")
        print("TOOLS PASS: Xcode %s; iOS SDK %s" % (xcode, sdk))
    elif command == "config":
        for key, value in read_config(Path(args[0])).items():
            print(key + "=" + value)
    elif command == "validate":
        validate(*args)
    elif command == "save":
        path, team, bundle, device = args
        validate(team, bundle, device)
        path = Path(path)
        fd, temporary = tempfile.mkstemp(prefix=path.name + ".", dir=str(path.parent))
        try:
            with os.fdopen(fd, "w") as handle:
                handle.write("# Local installation identity. Keep for renewal; never commit.\nTEAM_ID=%s\nBUNDLE_ID=%s\nDEVICE_ID=%s\n" % (team, bundle, device))
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
    elif command == "device":
        print(choose_device(Path(args[0]), args[1]))
    elif command == "profile":
        check_profile(*(Path(arg) for arg in args[:4]), *args[4:])
    else:
        raise ValueError("Unknown helper command")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, plistlib.InvalidFileException, json.JSONDecodeError) as error:
        print("ERROR: " + str(error), file=sys.stderr)
        sys.exit(1)
