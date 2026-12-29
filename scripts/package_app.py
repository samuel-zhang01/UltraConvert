"""Build the native app; conversion engines are installed separately."""

import hashlib
import json
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import sparkle

ROOT = Path(__file__).resolve().parents[1]
APP_SOURCES = sorted((ROOT / "src").glob("*.swift"))


def conversion_sources():
    return sorted([*(ROOT / "src").glob("*.py"), ROOT / "src/policy.xml"])


def localized_resources():
    """Produce the same string tables for a source install and the signed build."""

    def unique(items):
        mapping = dict(items)
        if len(mapping) != len(items):
            raise ValueError("Duplicate translation key")
        return mapping

    french = json.loads(
        (ROOT / "assets/locales/fr.json").read_text(encoding="utf-8"), object_pairs_hook=unique
    )
    # A mismatched format directive is unsafe for Foundation's variadic formatter.
    directives = re.compile(r"%(?:ld|@|%|.)|%$", re.DOTALL)
    for key, translation in french.items():
        tokens = directives.findall(key)
        if (
            not isinstance(translation, str)
            or not translation.strip()
            or any(token not in ("%ld", "%@", "%%") for token in tokens)
            or tokens != directives.findall(translation)
        ):
            raise ValueError(f"Invalid French translation or format placeholders for {key!r}")
    menu = {}
    for service in format_services():
        label = service["NSMenuItem"]["default"]
        if service["NSUserData"] == "choose":
            menu[label] = "Convertir ici avec UltraConvert — Choisir le format…"
        else:
            menu[label] = label.replace("Convert to ", "Convertir en ").replace(" with ", " avec ")
    resources = {}
    for table, translations in (("Localizable", french), ("ServicesMenu", menu)):
        for language, values in (("en", {key: key for key in translations}), ("fr", translations)):
            resources[f"{language}.lproj/{table}.strings"] = plistlib.dumps(
                values, fmt=plistlib.FMT_BINARY
            )
    return resources


def run(args):
    subprocess.run(list(map(str, args)), check=True)


def developer_id_details(identity):
    """Resolve a valid public app identity without exporting any credentials."""
    output = subprocess.check_output(
        ["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"], text=True
    )
    for digest, name in re.findall(r'([A-Fa-f0-9]{40}) "([^"]+)"', output):
        if name.startswith("Developer ID Application:") and identity in (digest, name):
            team = re.search(r"\(([A-Z0-9]+)\)$", name)
            if team:
                return {"sha1": digest, "name": name, "team": team[1]}
    raise RuntimeError(
        "No matching valid Developer ID Application identity. Create/import it in Keychain first; an Apple Development certificate cannot sign a public Developer ID release."
    )


def developer_id_identity(identity):
    """Resolve a valid Developer ID Application identity, never a development cert."""
    return developer_id_details(identity)["sha1"]


def build_architectures(architecture=None):
    """Resolve a supported native target independently of the build host."""
    if architecture is None or architecture == "native":
        architecture = platform.machine()
    if architecture == "universal":
        return ["arm64", "x86_64"]
    values = [architecture] if isinstance(architecture, str) else list(architecture)
    if not values or len(set(values)) != len(values) or not set(values) <= {"arm64", "x86_64"}:
        raise RuntimeError("Choose arm64, x86_64 or universal native architecture")
    return sorted(values)


def app_architectures(app):
    values = subprocess.check_output(
        ["/usr/bin/lipo", "-archs", Path(app) / "Contents/MacOS/UltraConvert"], text=True
    ).split()
    return build_architectures(values)


def architecture_label(architectures):
    values = build_architectures(architectures)
    return "universal" if len(values) == 2 else values[0]


def native_provenance(architecture=None):
    """Fingerprint every input that generates the native app or release container."""
    inputs = [
        *APP_SOURCES,
        ROOT / "widgets/QueueWidget.swift",
        *conversion_sources(),
        ROOT / "requirements.txt",
        ROOT / "scripts/sparkle.py",
        ROOT / "scripts/build_updates.py",
        ROOT / "VERSION",
        ROOT / "LICENSE",
        ROOT / "assets/UltraConvert.icns",
        ROOT / "assets/logo.png",
        ROOT / "assets/locales/fr.json",
        ROOT / "install.py",
        ROOT / "uninstall.py",
        *(
            ROOT / "scripts" / name
            for name in (
                "package_app.py",
                "build_release.py",
                "build_xcode_archive.py",
                "notarize.py",
            )
        ),
    ]
    files = {
        path.relative_to(ROOT).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sorted(inputs)
    }
    fingerprint = hashlib.sha256(
        json.dumps(files, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    return {
        "schema": 2,
        "version": (ROOT / "VERSION").read_text().strip(),
        "source_fingerprint": fingerprint,
        "files": files,
        "architectures": build_architectures(architecture),
    }


def build_queue_widget(contents, info, architectures):
    """Build an optional-at-runtime, sandboxed WidgetKit extension for macOS 27.3+."""
    bundle = contents / "PlugIns/QueueWidget.appex"
    macos = bundle / "Contents/MacOS"
    macos.mkdir(parents=True)
    widget_info = {
        "CFBundleIdentifier": info["CFBundleIdentifier"] + ".queue",
        "CFBundleExecutable": "QueueWidget",
        "CFBundleName": "UltraConvert",
        "CFBundleVersion": info["CFBundleVersion"],
        "CFBundleShortVersionString": info["CFBundleShortVersionString"],
        "CFBundlePackageType": "XPC!",
        "LSMinimumSystemVersion": "27.3",
        "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
    }
    (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps(widget_info))
    with tempfile.TemporaryDirectory(prefix="ultraconvert-widget-") as temp:
        slices = []
        for arch in architectures:
            binary = Path(temp) / arch if len(architectures) > 1 else macos / "QueueWidget"
            run(
                [
                    "/usr/bin/xcrun",
                    "swiftc",
                    "-parse-as-library",
                    "-Osize",
                    "-target",
                    f"{arch}-apple-macosx27.3",
                    "-application-extension",
                    "-module-name",
                    "QueueWidget",
                    "-Xlinker",
                    "-e",
                    "-Xlinker",
                    "_NSExtensionMain",
                    ROOT / "src/QueueAttributes.swift",
                    ROOT / "widgets/QueueWidget.swift",
                    "-o",
                    binary,
                ]
            )
            slices.append(binary)
        if len(slices) > 1:
            run(["/usr/bin/lipo", "-create", *slices, "-output", macos / "QueueWidget"])
    return bundle


def sign_queue_widget(bundle, identity):
    with tempfile.TemporaryDirectory(prefix="ultraconvert-widget-") as temp:
        entitlements = Path(temp) / "QueueWidget.entitlements"
        entitlements.write_bytes(plistlib.dumps({"com.apple.security.app-sandbox": True}))
        run(
            [
                "/usr/bin/codesign",
                "--force",
                "--sign",
                identity,
                "--options",
                "runtime",
                "--timestamp=none" if identity == "-" else "--timestamp",
                "--entitlements",
                entitlements,
                bundle,
            ]
        )


def build_app(destination, sign_identity=None, architecture=None, update_test_config=None):
    architectures = build_architectures(architecture)
    provenance = native_provenance(architectures)
    version = (ROOT / "VERSION").read_text().strip()
    icon = ROOT / "assets/UltraConvert.icns"
    if not icon.is_file():
        raise RuntimeError("Missing app icon. Run python3 scripts/build_brand.py first.")
    app = Path(destination) / "UltraConvert.app"
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    (contents / "Resources").mkdir()
    with (
        sparkle.distribution() as dependency,
        tempfile.TemporaryDirectory(prefix="ultraconvert-native-slices-") as temp,
    ):
        slices = []
        for arch in architectures:
            binary = (
                Path(temp) / arch if len(architectures) > 1 else contents / "MacOS/UltraConvert"
            )
            run(
                [
                    "/usr/bin/xcrun",
                    "swiftc",
                    "-Osize",
                    "-parse-as-library",
                    "-target",
                    f"{arch}-apple-macosx13.0",
                    "-framework",
                    "AppKit",
                    *(["-D", "ULTRACONVERT_UPDATE_TESTS"] if update_test_config else []),
                    "-F",
                    dependency,
                    "-framework",
                    "Sparkle",
                    "-Xlinker",
                    "-rpath",
                    "-Xlinker",
                    "@executable_path/../Frameworks",
                    *APP_SOURCES,
                    "-o",
                    binary,
                ]
            )
            slices.append(binary)
        if len(slices) > 1:
            run(["/usr/bin/lipo", "-create", *slices, "-output", contents / "MacOS/UltraConvert"])
        identity = developer_id_identity(sign_identity) if sign_identity else "-"
        sparkle.embed(
            dependency, contents, identity, "--timestamp" if sign_identity else "--timestamp=none"
        )
        shutil.copyfile(dependency / "LICENSE", contents / "Resources/Sparkle-LICENSE")
    # Keep runtime/exported symbols; discard local/debug names before signing.
    run(["/usr/bin/strip", "-S", "-x", contents / "MacOS/UltraConvert"])
    info = {
        "CFBundleIdentifier": "local.ultraconvert",
        "CFBundleName": "UltraConvert",
        "CFBundleDisplayName": "UltraConvert",
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": "UltraConvert",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": version,
        "CFBundleShortVersionString": version,
        "CFBundleIconFile": "UltraConvert",
        "NSHighResolutionCapable": True,
        "SUFeedURL": sparkle.FEED_URL,
        "SUPublicEDKey": sparkle.PUBLIC_KEY,
        "SUEnableAutomaticChecks": True,
        "SUAutomaticallyUpdate": False,
        "SUEnableSystemProfiling": False,
        "SUVerifyUpdateBeforeExtraction": True,
        "SURequireSignedFeed": True,
        "SUSignedFeedFailureExpirationInterval": 0,
        "UCUpdateChannel": "stable",
        "LSMinimumSystemVersion": "13.0",
        "NSHumanReadableCopyright": "© 2026 UltraConvert contributors. MIT licence.",
        "NSServices": format_services(),
        "CFBundleDocumentTypes": [
            {
                "CFBundleTypeName": "Convertible files",
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "None",
                "LSItemContentTypes": ["public.data"],
            }
        ],
    }
    if update_test_config:
        # Test builds cannot pass the public source-provenance release gate.
        info.update(update_test_config)
        provenance["update_test_build"] = True
    info["NSSupportsLiveActivities"] = True
    widget = build_queue_widget(contents, info, architectures)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    (contents / "Resources/UltraConvert.icns").write_bytes(icon.read_bytes())
    (contents / "Resources/LICENSE").write_bytes((ROOT / "LICENSE").read_bytes())
    for relative, payload in localized_resources().items():
        resource = contents / "Resources" / relative
        resource.parent.mkdir(exist_ok=True)
        resource.write_bytes(payload)
    source = contents / "Resources/Source"
    source.mkdir()
    for path in conversion_sources():
        shutil.copyfile(path, source / path.name)
    shutil.copyfile(ROOT / "requirements.txt", contents / "Resources/requirements.txt")
    (contents / "Resources/ultraconvert-managed.json").write_text(
        json.dumps({"owner": "UltraConvert", "version": version}) + "\n"
    )
    # Keep repair templates in every native app, including installer releases.
    # The native installer fills in the actual app path without running Python.
    sys.path.insert(0, str(ROOT))
    from install import workflow

    for mode, name in (
        ("here", "Convert Here with UltraConvert"),
        ("destination", "Convert to Destination with UltraConvert"),
    ):
        workflow(contents / "Resources/FinderActions" / (name + ".workflow"), mode)
    expected = native_provenance(architectures)
    if update_test_config:
        expected["update_test_build"] = True
    if provenance != expected:
        raise RuntimeError("Native source inputs changed while compiling the app")
    (contents / "Resources/native-provenance.json").write_text(
        json.dumps(provenance, indent=2, sort_keys=True) + "\n"
    )
    sign_queue_widget(widget, identity)
    signing = [
        "/usr/bin/codesign",
        "--force",
        "--sign",
        identity,
        "--options",
        "runtime",
        "--timestamp" if sign_identity else "--timestamp=none",
    ]
    if not sign_identity:
        # Ad-hoc development builds have no Team ID for library validation.
        # Developer ID distributions never receive this debug-only exception.
        entitlements = contents / "Resources/development-entitlements.plist"
        entitlements.write_bytes(
            plistlib.dumps({"com.apple.security.cs.disable-library-validation": True})
        )
        signing.extend(["--entitlements", entitlements])
    run([*signing, app])
    run(["/usr/bin/codesign", "--verify", "--deep", "--strict", app])
    return app


def format_services():
    """A small set of Finder presets. Every service opens a batch for review."""
    services = [
        {
            "NSMenuItem": {"default": f"Convert to {label} with UltraConvert"},
            "NSMessage": "prepareConversion",
            "NSPortName": "UltraConvert",
            "NSUserData": target,
            "NSSendFileTypes": types,
            "NSRequiredContext": {"NSApplicationIdentifier": "com.apple.finder"},
            "NSServiceDescription": "Choose this format, review the batch in UltraConvert, then click Convert.",
        }
        for label, target, types in [
            ("PNG", "png", ["public.image"]),
            ("JPEG", "jpg", ["public.image"]),
            ("WebP", "webp", ["public.image"]),
            ("MP3", "mp3", ["public.audiovisual-content"]),
            ("Opus", "opus", ["public.audiovisual-content"]),
            ("MP4", "mp4", ["public.movie"]),
        ]
    ]
    services.append(
        {
            "NSMenuItem": {"default": "Convert Here with UltraConvert — Choose Format…"},
            "NSMessage": "prepareConversion",
            "NSPortName": "UltraConvert",
            "NSUserData": "choose",
            "NSSendFileTypes": ["public.data"],
            "NSRequiredContext": {"NSApplicationIdentifier": "com.apple.finder"},
            "NSServiceDescription": "Choose Audio, Video, Images, Documents, Geospatial or Structured data, then review the conversion.",
        }
    )
    return services


def validate_prebuilt(app, require_host=True, architecture=None):
    app = Path(app)
    data = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if (
        data.get("CFBundleIdentifier") != "local.ultraconvert"
        or data.get("CFBundleShortVersionString") != (ROOT / "VERSION").read_text().strip()
    ):
        raise RuntimeError("Prebuilt app version/identifier does not match this source release")
    marker = json.loads((app / "Contents/Resources/ultraconvert-managed.json").read_text())
    if marker.get("owner") != "UltraConvert":
        raise RuntimeError("Prebuilt app is not marked as UltraConvert")
    if (app / "Contents/Resources/UltraConvert.icns").read_bytes() != (
        ROOT / "assets/UltraConvert.icns"
    ).read_bytes():
        raise RuntimeError("Prebuilt icon does not match this release")
    architectures = app_architectures(app)
    if architecture is not None and architectures != build_architectures(architecture):
        raise RuntimeError("Prebuilt app architectures do not match the requested release target")
    if require_host and platform.machine() not in architectures:
        raise RuntimeError(
            "This prebuilt app does not support this Mac. Install with --build-from-source."
        )
    run(["/usr/bin/codesign", "--verify", "--deep", "--strict", app])
    return app


def validate_notarized_app(app, sign_identity, architecture=None):
    """Reuse only this source's exact signed, stapled and Gatekeeper-accepted app."""
    app = validate_prebuilt(app, require_host=False, architecture=architecture)
    provenance_path = app / "Contents/Resources/native-provenance.json"
    try:
        provenance = json.loads(provenance_path.read_text())
    except (OSError, ValueError) as error:
        raise RuntimeError("Notarized app has no valid native source provenance") from error
    if provenance != native_provenance(app_architectures(app)):
        raise RuntimeError("Notarized app was built from different native source inputs")
    validate_update_payload(app)
    if (app / "Contents/Resources/runtime-manifest.json").exists():
        raise RuntimeError("This public installer cannot reuse a bundled-engine development app")
    identity = developer_id_details(sign_identity)
    requirement = (
        f'anchor apple generic and certificate leaf = H"{identity["sha1"]}" '
        f'and certificate leaf[subject.OU] = "{identity["team"]}"'
    )
    run(["/usr/bin/codesign", "--verify", "--deep", "--strict", "-R=" + requirement, app])
    description = subprocess.run(
        ["/usr/bin/codesign", "--display", "--verbose=4", "--entitlements", ":-", str(app)],
        check=True,
        text=True,
        capture_output=True,
    )
    display = description.stderr
    entitlements = getattr(description, "stdout", "") or ""
    if entitlements.strip() and plistlib.loads(entitlements.encode()):
        raise RuntimeError("Public app has unexpected development/security entitlements")
    flags = re.search(r"^.*flags=.*\(([^)]*)\)", display, re.M)
    if (
        f"Authority={identity['name']}" not in display.splitlines()
        or f"TeamIdentifier={identity['team']}" not in display.splitlines()
        or not flags
        or "runtime" not in flags[1].split(",")
        or not re.search(r"^Timestamp=.+$", display, re.M)
    ):
        raise RuntimeError(
            "Exported app lacks the expected Developer ID/team, Hardened Runtime or timestamp"
        )
    run(["/usr/bin/xcrun", "stapler", "validate", app])
    run(["/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=2", app])
    return app


def validate_update_payload(app):
    """Bind the feed, signing key and conversion code to this exact source tree."""
    contents = Path(app) / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    expected = {
        "SUFeedURL": sparkle.FEED_URL,
        "SUPublicEDKey": sparkle.PUBLIC_KEY,
        "SUVerifyUpdateBeforeExtraction": True,
        "SURequireSignedFeed": True,
        "SUSignedFeedFailureExpirationInterval": 0,
        "SUEnableSystemProfiling": False,
    }
    if any(info.get(key) != value for key, value in expected.items()):
        raise RuntimeError("App update security configuration does not match this release")
    widget = contents / "PlugIns/QueueWidget.appex"
    metadata = widget / "Contents/Info.plist"
    binary = widget / "Contents/MacOS/QueueWidget"
    if (
        info.get("NSSupportsLiveActivities") is not True
        or any(path.is_symlink() or not path.is_file() for path in (metadata, binary))
        or any(
            path.is_symlink()
            for path in (contents / "PlugIns", widget, widget / "Contents", binary.parent)
        )
    ):
        raise RuntimeError("Missing or untrusted queue widget")
    manifest = plistlib.loads(metadata.read_bytes())
    if (
        manifest.get("CFBundleIdentifier") != "local.ultraconvert.queue"
        or manifest.get("CFBundleExecutable") != "QueueWidget"
        or manifest.get("CFBundlePackageType") != "XPC!"
        or manifest.get("NSExtension")
        != {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}
        or manifest.get("CFBundleVersion") != info.get("CFBundleVersion")
        or binary.stat().st_size == 0
    ):
        raise RuntimeError("Invalid queue widget configuration")
    for relative, payload in localized_resources().items():
        sealed = contents / "Resources" / relative
        if sealed.is_symlink() or not sealed.is_file() or sealed.read_bytes() != payload:
            raise RuntimeError("Sealed language resources do not match this release")
    for path in conversion_sources():
        sealed = contents / "Resources/Source" / path.name
        if sealed.is_symlink() or not sealed.is_file() or sealed.read_bytes() != path.read_bytes():
            raise RuntimeError("Sealed conversion source does not match this release")
    if (contents / "Resources/requirements.txt").read_bytes() != (
        ROOT / "requirements.txt"
    ).read_bytes():
        raise RuntimeError("Sealed engine requirements do not match this release")
    sdk_info = plistlib.loads(
        (contents / "Frameworks/Sparkle.framework/Resources/Info.plist").read_bytes()
    )
    if sdk_info.get("CFBundleShortVersionString") != sparkle.VERSION:
        raise RuntimeError("App embeds a different Sparkle version")
