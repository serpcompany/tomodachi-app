#!/usr/bin/env python3
"""Fails when the App Store privacy label and the privacy manifests disagree (#296).

App Store Connect keeps one App Privacy label for the app record, iPhone and Mac alike, written down in both
`app-info/en-US.json` files (`appPrivacy`). The manifests that ship in the apps must say the same: each collected
type, whether it's linked to the user, whether it's used for tracking, and its purposes. This checks that:

- the iPhone's and the Mac's `appPrivacy` blocks are equal;
- the iPhone app's and the Mac's NSPrivacyCollectedDataTypes map one-to-one to `appPrivacy`'s data types, with the
  same linked and tracking answers and the same purposes;
- the widgets' NSPrivacyCollectedDataTypes is empty: they never sign in (ios-demo/app-store.md).

It reads the checked-in files, not a build. The finish gate runs it.

    scripts/check-privacy-label.py [repo root]

Exit 0 with one summary line when they agree; 1 with one line per difference; 2 when a file can't be read.
"""
import json
import plistlib
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent

APP_INFO = ["ios-demo/metadata/app-info/en-US.json", "mac-demo/metadata/app-info/en-US.json"]
APP_MANIFESTS = ["ios-demo/Tomodachi/Resources/PrivacyInfo.xcprivacy",
                 "mac-demo/NotchBuddy/Resources/PrivacyInfo.xcprivacy"]
EMPTY_MANIFESTS = ["ios-demo/Tomodachi/Widgets/PrivacyInfo.xcprivacy"]

# App Store Connect's names (as appPrivacy writes them) for the manifest's keys. Only the types Tomodachi declares are
# here; a new one goes in from Apple's list (NSPrivacyCollectedDataType in Apple's bundle resources documentation).
TYPES = {
    "Contact Info → Email Address": "NSPrivacyCollectedDataTypeEmailAddress",
    "Contact Info → Name": "NSPrivacyCollectedDataTypeName",
    "Identifiers → User ID": "NSPrivacyCollectedDataTypeUserID",
    "User Content → Other User Content": "NSPrivacyCollectedDataTypeOtherUserContent",
    "Other Data → Other Data Types": "NSPrivacyCollectedDataTypeOtherDataTypes",
}
PURPOSES = {
    "Third-Party Advertising": "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
    "Developer's Advertising or Marketing": "NSPrivacyCollectedDataTypePurposeDeveloperAdvertising",
    "Analytics": "NSPrivacyCollectedDataTypePurposeAnalytics",
    "Product Personalization": "NSPrivacyCollectedDataTypePurposeProductPersonalization",
    "App Functionality": "NSPrivacyCollectedDataTypePurposeAppFunctionality",
    "Other Purposes": "NSPrivacyCollectedDataTypePurposeOther",
}

problems = []


def read(path, loader):
    try:
        with open(ROOT / path, "rb") as f:
            return loader(f)
    except (OSError, ValueError, plistlib.InvalidFileException) as e:
        print(f"privacy label: can't read {path}: {e}")
        sys.exit(2)


def from_label(privacy, where):
    """appPrivacy as {manifest key: (linked, tracking, purposes)}."""
    if not isinstance(privacy, dict):
        problems.append(f"{where}: appPrivacy should be an object with collectsData and dataTypes")
        return {}
    types = privacy.get("dataTypes") or []
    if not privacy.get("collectsData") and types:
        problems.append(f"{where}: collectsData is false but dataTypes lists {len(types)}")
    out = {}
    for t in types if privacy.get("collectsData") else []:
        name, purposes = t.get("type"), t.get("purposes") or []
        if name not in TYPES:
            problems.append(f"{where}: unknown data type {name!r}; add its manifest key to TYPES in this script")
            continue
        unknown = [p for p in purposes if p not in PURPOSES]
        if unknown:
            problems.append(f"{where}: {name}: unknown purposes {unknown}")
        if TYPES[name] in out:
            problems.append(f"{where}: {name} is listed twice")
        out[TYPES[name]] = (t.get("linkedToUser"), t.get("usedForTracking"),
                            sorted(PURPOSES.get(p, p) for p in purposes))
    return out


def from_manifest(path):
    out = {}
    for d in read(path, plistlib.load).get("NSPrivacyCollectedDataTypes") or []:
        key = d.get("NSPrivacyCollectedDataType")
        if key in out:
            problems.append(f"{path}: {key} is listed twice")
        out[key] = (d.get("NSPrivacyCollectedDataTypeLinked"), d.get("NSPrivacyCollectedDataTypeTracking"),
                    sorted(d.get("NSPrivacyCollectedDataTypePurposes") or []))
    return out


labels = [read(p, json.load).get("appPrivacy") for p in APP_INFO]
if labels[0] != labels[1]:
    problems.append(f"{APP_INFO[0]} and {APP_INFO[1]} differ in appPrivacy; App Store Connect keeps one label for both")
expected = from_label(labels[0], APP_INFO[0])

for path in APP_MANIFESTS:
    actual = from_manifest(path)
    for key in sorted(expected.keys() - actual.keys()):
        problems.append(f"{path}: missing {key}, which appPrivacy declares")
    for key in sorted(actual.keys() - expected.keys()):
        problems.append(f"{path}: has {key}, which appPrivacy doesn't declare")
    for key in sorted(expected.keys() & actual.keys()):
        if expected[key] != actual[key]:
            problems.append(f"{path}: {key} is (linked, tracking, purposes) {actual[key]}; appPrivacy says {expected[key]}")

for path in EMPTY_MANIFESTS:
    if from_manifest(path):
        problems.append(f"{path}: NSPrivacyCollectedDataTypes should be empty; the widgets never sign in")

if problems:
    print("\n".join(problems))
    sys.exit(1)
print(f"privacy label: ok ({len(expected)} types, the same in both app-info files and both app manifests; "
      "the widgets' collects none)")
