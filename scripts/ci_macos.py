#!/usr/bin/env python3
"""Run maintained native gates without installing into the owner's home."""

import json
import os
import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT))
import package_app

import install


def run(args, **kwargs):
    subprocess.run([str(value) for value in args], cwd=ROOT, check=True, **kwargs)


def check_localizations(work, app):
    # Keep the test binary separate from the sealed release payload.
    contents = work / "LanguageTests.app/Contents"
    binary = contents / "MacOS/LanguageTests"
    binary.parent.mkdir(parents=True)
    (contents / "Info.plist").write_bytes(
        plistlib.dumps(
            {
                "CFBundleIdentifier": "local.ultraconvert.tests.language",
                "CFBundleExecutable": "LanguageTests",
                "CFBundleDevelopmentRegion": "en",
                "CFBundlePackageType": "APPL",
            }
        )
    )
    for relative in package_app.localized_resources():
        destination = contents / "Resources" / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes((app / "Contents/Resources" / relative).read_bytes())
    run(
        [
            "xcrun",
            "swiftc",
            "-parse-as-library",
            "-D",
            "ULTRACONVERT_INTERFACE_TESTS",
            "-framework",
            "AppKit",
            *package_app.APP_SOURCES,
            ROOT / "tests/test_localization.swift",
            "-o",
            binary,
        ]
    )
    for language in ("en", "fr", "fr_CA", "de"):
        run(
            [
                binary,
                "fr" if language.startswith("fr") else "en",
                "-AppleLanguages",
                f"({language})",
            ]
        )


def main():
    if sys.platform != "darwin" or sys.version_info[:2] != (3, 15):
        raise RuntimeError("Native CI requires macOS with Python 3.15 and installed public engines")
    os.umask(0o077)
    parent = os.environ.get("RUNNER_TEMP")
    with tempfile.TemporaryDirectory(prefix="ultraconvert-native-ci-", dir=parent) as temporary:
        work = Path(temporary)
        # Compile/sign only a disposable ad-hoc development app. Do not launch
        # its normal entrypoint or call install.main/install_payload.
        app = package_app.build_app(work)
        package_app.validate_update_payload(app)
        widget = app / "Contents/PlugIns/QueueWidget.appex"
        permissions = plistlib.loads(
            subprocess.check_output(
                ["/usr/bin/codesign", "--display", "--entitlements", ":-", widget],
                stderr=subprocess.DEVNULL,
            )
        )
        if permissions != {"com.apple.security.app-sandbox": True}:
            raise RuntimeError("Queue widget must run in the sandbox with no extra permissions")
        check_localizations(work, app)
        native = app / "Contents/MacOS/UltraConvert"
        version = subprocess.check_output([str(native), "--version"], text=True).strip()
        if version != (ROOT / "VERSION").read_text().strip():
            raise RuntimeError("Native version command does not match VERSION")
        fixture_home = work / "fixture-home"
        actions = fixture_home / "Library/Services"
        for mode, name in (
            ("here", "Convert Here with UltraConvert"),
            ("destination", "Convert to Destination with UltraConvert"),
        ):
            install.workflow(actions / (name + ".workflow"), mode, app_path=app)
        run(
            [
                app / "Contents/MacOS/UltraConvert",
                "--brand-workflows",
                *sorted(actions.glob("*.workflow")),
            ]
        )
        fixture_support = fixture_home / "Library/Application Support/UltraConvert"
        fixture_support.mkdir(parents=True)
        (fixture_support / ".venv").symlink_to(Path(sys.prefix), target_is_directory=True)
        (fixture_support / "src").symlink_to(
            app / "Contents/Resources/Source", target_is_directory=True
        )
        cli_environment = {
            **os.environ,
            "HOME": str(fixture_home),
            "CFFIXED_USER_HOME": str(fixture_home),
        }
        cli_setup = json.loads(
            subprocess.check_output([str(native), "--check-setup"], text=True, env=cli_environment)
        )
        if not cli_setup["ok"]:
            raise RuntimeError("Native setup command failed against disposable fixtures")
        for filename in ("test_conversion.py", "test_edges.py"):
            run([sys.executable, ROOT / "tests" / filename])
        report = work / "interface.json"
        with report.open("w") as output:
            run(
                [
                    sys.executable,
                    ROOT / "src/convert.py",
                    "--inspect",
                    "--",
                    *sorted((ROOT / "examples").glob("*")),
                ],
                stdout=output,
            )
        sources = sorted((ROOT / "src").glob("*.swift"))
        for name in (
            "interface",
            "roundtrip",
            "guidance",
            "backend",
            "automation",
            "rule_editor",
            "updates",
            "startup",
            "settings",
            "compression",
            "report",
        ):
            binary = work / ("test-" + name)
            run(
                [
                    "xcrun",
                    "swiftc",
                    "-Osize",
                    "-parse-as-library",
                    "-D",
                    "ULTRACONVERT_INTERFACE_TESTS",
                    "-framework",
                    "AppKit",
                    *sources,
                    ROOT / "tests" / ("test_" + name + ".swift"),
                    "-o",
                    binary,
                ]
            )
            arguments = [report] if name == "interface" else [actions] if name == "backend" else []
            if name == "roundtrip":
                run([binary, fixture_support], env=cli_environment)
            else:
                run([binary, *arguments])
        for name in (
            "security",
            "batch",
            "installer",
            "diagnostics",
            "release",
            "runtime",
            "pdf",
            "compression",
        ):
            run(
                [
                    sys.executable,
                    "-m",
                    "unittest",
                    "discover",
                    "-s",
                    "tests",
                    "-p",
                    "test_" + name + ".py",
                    "-v",
                ],
                env={**os.environ, "ULTRACONVERT_TEST_APP": str(app)},
            )
        # Explicit fixture home makes this setup check independent of owner's
        # installed Finder actions or runtime state.
        sys.path.insert(0, str(ROOT / "src"))
        import diagnostics

        setup = diagnostics.check_setup(home=fixture_home)
        print(json.dumps(setup))
        if not setup["ok"]:
            raise RuntimeError("Disposable native setup checks failed")


if __name__ == "__main__":
    main()
