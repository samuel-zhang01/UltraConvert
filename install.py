#!/usr/bin/env python3
"""Install the native app and Finder Quick Action for the current user."""

import argparse
import datetime
import fcntl
import hashlib
import json
import plistlib
import shlex
import shutil
import subprocess
import sys
import tempfile
import uuid
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "scripts"))
from package_app import build_app, validate_prebuilt

ROOT = Path(__file__).resolve().parent
HOME_DIR = Path.home()
SUPPORT = HOME_DIR / "Library/Application Support/UltraConvert"
APP = HOME_DIR / "Applications/UltraConvert.app"
SERVICE = HOME_DIR / "Library/Services/Convert Files with UltraConvert.workflow"
SERVICES = {
    "here": HOME_DIR / "Library/Services/Convert Here with UltraConvert.workflow",
    "destination": HOME_DIR / "Library/Services/Convert to Destination with UltraConvert.workflow",
}


def run(args):
    subprocess.run(list(map(str, args)), check=True)


def installed_app_destination(home_dir=None, support_dir=None, system_app=None):
    """Reuse one owned installation in the supported roots; never create a duplicate."""
    home = Path(home_dir) if home_dir is not None else HOME_DIR
    support = Path(support_dir) if support_dir is not None else SUPPORT
    user_app = home / "Applications/UltraConvert.app"
    shared_app = (
        Path(system_app) if system_app is not None else Path("/Applications/UltraConvert.app")
    )
    candidates = (user_app, shared_app)
    for path in candidates:
        if path.parent.is_symlink():
            raise RuntimeError(f"Unmanaged Applications folder; left in place: {path.parent}")
    if support.is_symlink():
        raise RuntimeError(f"Unmanaged runtime; left in place: {support}")
    try:
        record = json.loads((support / "installation.json").read_text())
    except (OSError, ValueError):
        record = {}
    if not isinstance(record, dict):
        record = {}
    recorded = record.get("app")
    if record.get("owner") == "UltraConvert" and recorded:
        if not isinstance(recorded, str) or Path(recorded) not in candidates:
            raise RuntimeError(
                "The recorded app location is outside the supported Applications folders; no files were changed"
            )
    existing = [path for path in candidates if path.exists() or path.is_symlink()]
    for path in existing:
        if not managed(path, "Contents/Resources/ultraconvert-managed.json"):
            raise RuntimeError(f"Unmanaged installation; left in place: {path}")
    if len(existing) > 1:
        raise RuntimeError(
            "Multiple UltraConvert apps exist in Applications. Keep one owned installation before updating; no files were changed"
        )
    return existing[0] if existing else user_app


def workflow(path, mode="destination", app_path=None):
    contents = path / "Contents"
    contents.mkdir(parents=True)
    resources = contents / "Resources"
    resources.mkdir()
    icon = (ROOT / "assets/logo.png").read_bytes()
    (resources / "workflowCustomImage.png").write_bytes(icon)
    target = (
        shlex.quote(str(app_path))
        if app_path is not None
        else '"$HOME/Applications/UltraConvert.app"'
    )
    command = f'/usr/bin/open -n -a {target} --args --mode {mode} -- "$@"'
    action = {
        "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action",
        "ActionName": "Run Shell Script",
        "BundleIdentifier": "com.apple.RunShellScript",
        "ActionParameters": {
            "COMMAND_STRING": command,
            "inputMethod": 1,
            "shell": "/bin/zsh",
            "source": "",
            "CheckedForUserDefaultShell": True,
        },
        "AMAccepts": {"Container": "List", "Optional": False, "Types": ["com.apple.cocoa.string"]},
        "AMProvides": {"Container": "List", "Types": ["com.apple.cocoa.string"]},
        "AMActionVersion": "2.0.3",
        "AMApplication": ["Automator"],
        "Class Name": "RunShellScriptAction",
        "isViewVisible": True,
        "CanShowWhenRun": True,
        "CanShowSelectedItemsWhenRun": False,
        "InputUUID": str(uuid.uuid4()),
        "OutputUUID": str(uuid.uuid4()),
        "UUID": str(uuid.uuid4()),
        "Category": ["AMCategoryUtilities"],
        "CFBundleVersion": "2.0.3",
        "AMParameterProperties": {
            key: {}
            for key in (
                "COMMAND_STRING",
                "inputMethod",
                "shell",
                "source",
                "CheckedForUserDefaultShell",
            )
        },
    }
    meta = {
        "workflowTypeIdentifier": "com.apple.Automator.servicesMenu",
        "applicationBundleID": "com.apple.finder",
        "applicationBundleIDsByPath": {
            "/System/Library/CoreServices/Finder.app": "com.apple.finder"
        },
        "applicationPath": "/System/Library/CoreServices/Finder.app",
        "applicationPaths": ["/System/Library/CoreServices/Finder.app"],
        "serviceApplicationBundleID": "com.apple.finder",
        "serviceApplicationPath": "/System/Library/CoreServices/Finder.app",
        "inputTypeIdentifier": "com.apple.Automator.fileSystemObject",
        "serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject",
        "outputTypeIdentifier": "com.apple.Automator.nothing",
        "serviceOutputTypeIdentifier": "com.apple.Automator.nothing",
        "presentationMode": 15,
        "processesInput": 0,
        "serviceProcessesInput": 0,
        "useAutomaticInputType": 0,
        "customImageFileData": icon,
        "customImageFileExtension": "png",
    }
    document = {
        "AMDocumentVersion": "2",
        "AMApplicationVersion": "2.10",
        "AMApplicationBuild": "525",
        "actions": [{"action": action, "isViewVisible": True}],
        "connectors": {},
        "workflowMetaData": meta,
    }
    (contents / "document.wflow").write_bytes(plistlib.dumps(document))
    service_info = {
        "NSServices": [
            {
                "NSMenuItem": {"default": path.stem},
                "NSBackgroundColorName": "background",
                "NSMessage": "runWorkflowAsService",
                "NSIconName": "workflowCustomImage",
                "NSSendFileTypes": ["public.item"],
                "NSRequiredContext": {"NSApplicationIdentifier": "com.apple.finder"},
            }
        ],
    }
    (contents / "Info.plist").write_bytes(plistlib.dumps(service_info))
    marker = {"owner": "UltraConvert"}
    if app_path is not None:
        marker["app"] = str(app_path)
    (contents / "ultraconvert-managed.json").write_text(json.dumps(marker) + "\n")


def managed(path, marker, legacy_runtime=False):
    if path.is_symlink():
        return False
    try:
        data = json.loads((path / marker).read_text())
        return isinstance(data, dict) and (
            data.get("owner") == "UltraConvert"
            or (legacy_runtime and data.get("owner") is None and data.get("app") == str(APP))
        )
    except (OSError, ValueError):
        return False


def install_payload(payload):
    """Stage all files, swap by rename, and roll back every swap on failure."""
    transaction = uuid.uuid4().hex[:12]
    backup = (
        SUPPORT
        / "backups"
        / (datetime.datetime.now().astimezone().strftime("%Y-%m-%d_%H-%M-%S_") + transaction)
    )
    staged, swapped = [], []
    try:
        for source, dest in payload:
            dest.parent.mkdir(parents=True, exist_ok=True)
            fresh = dest.parent / (".ultraconvert-new-" + transaction + "-" + dest.name)
            old = dest.parent / (".ultraconvert-old-" + transaction + "-" + dest.name)
            staged.append((fresh, dest, old))
            if source.suffix in (".app", ".workflow") and sys.platform == "darwin":
                # Preserve macOS bundle metadata, including Finder document icons.
                run(["/usr/bin/ditto", source, fresh])
            else:
                shutil.copytree(
                    source,
                    fresh,
                    symlinks=dest == SUPPORT / ".venv",
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"),
                )
            if dest.exists() and dest.suffix == ".app":
                backup.mkdir(parents=True, exist_ok=True)
                zipped = backup / (dest.name + ".zip")
                run(["/usr/bin/ditto", "-c", "-k", "--keepParent", dest, zipped])
                with zipfile.ZipFile(zipped) as archive:
                    if archive.testzip() is not None:
                        raise RuntimeError(
                            "App backup failed verification; installation was retained"
                        )
                    for path in dest.rglob("*"):
                        if path.is_file() and not path.is_symlink():
                            saved = archive.read(dest.name + "/" + str(path.relative_to(dest)))
                            if (
                                hashlib.sha256(saved).digest()
                                != hashlib.sha256(path.read_bytes()).digest()
                            ):
                                raise RuntimeError("App backup differs; installation was retained")
        for fresh, dest, old in staged:
            if dest.exists():
                dest.rename(old)
            swapped.append((fresh, dest, old))
            fresh.rename(dest)
    except BaseException:
        for _fresh, dest, old in reversed(swapped):
            if dest.exists():
                shutil.rmtree(dest)
            if old.exists():
                old.rename(dest)
        raise
    finally:
        for fresh, _, _ in staged:
            if fresh.exists():
                shutil.rmtree(fresh)
    # The transaction has committed. Retain old runtimes/workflows as backups;
    # keep old apps zipped to prevent duplicate LaunchServices registrations.
    for _, dest, old in swapped:
        if old.exists():
            if dest.suffix == ".app":
                shutil.rmtree(old)
            else:
                backup.mkdir(parents=True, exist_ok=True)
                old.rename(backup / dest.name)


def main():
    global APP
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--skip-deps", action="store_true", help="Dependencies were already installed"
    )
    parser.add_argument(
        "--build-from-source",
        action="store_true",
        help="Compile even if release contains a prebuilt app",
    )
    args = parser.parse_args()
    if sys.platform != "darwin":
        raise RuntimeError("The native app and Finder actions require macOS")
    APP = installed_app_destination()
    for path, marker in [
        (APP, "Contents/Resources/ultraconvert-managed.json"),
        *[(p, "Contents/ultraconvert-managed.json") for p in [SERVICE, *SERVICES.values()]],
    ]:
        if (path.exists() or path.is_symlink()) and not managed(path, marker):
            raise RuntimeError(f"Unmanaged installation; left in place: {path}")
    if SUPPORT.is_symlink() or (
        SUPPORT.exists() and not managed(SUPPORT, "installation.json", legacy_runtime=True)
    ):
        raise RuntimeError(f"Unmanaged runtime; left in place: {SUPPORT}")
    if (SUPPORT / "src").is_symlink() or (SUPPORT / ".venv").is_symlink():
        raise RuntimeError("Runtime source/environment must not be symlinks")
    SUPPORT.mkdir(parents=True, exist_ok=True)
    # Record ownership before initial dependency setup, so interrupted installs can retry.
    if not (SUPPORT / "installation.json").exists():
        (SUPPORT / "installation.json").write_text('{"owner":"UltraConvert"}\n')
    lock = (SUPPORT / "install.lock").open("w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise RuntimeError("Another UltraConvert installation is running") from None
    if not args.skip_deps:
        brew = shutil.which("brew")
        if not brew:
            raise RuntimeError("Install Homebrew first from https://brew.sh")
        for name in (
            "ffmpeg-full",
            "imagemagick",
            "pandoc",
            "poppler",
            "gdal",
            "mac",
            "python@3.15",
        ):
            if subprocess.run(
                [brew, "list", "--versions", name], stdout=subprocess.DEVNULL, check=False
            ).returncode:
                run([brew, "install", name])
        if not Path("/Applications/calibre.app").exists():
            run([brew, "install", "--cask", "calibre"])
    python = Path("/opt/homebrew/opt/python@3.15/bin/python3.15")
    if not python.exists():
        python = Path("/usr/local/opt/python@3.15/bin/python3.15")
    if not python.exists():
        raise RuntimeError("Homebrew Python 3.15 is required for the installed GDAL bindings")
    with tempfile.TemporaryDirectory(prefix="ultraconvert-convert-install-") as temp:
        build = Path(temp)
        # Build and verify a fresh matching runtime before replacing an older
        # Python environment; an interrupted install leaves the old one intact.
        staged_runtime = build / ".venv"
        run([python, "-m", "venv", "--system-site-packages", staged_runtime])
        runtime = staged_runtime / "bin/python"
        run(
            [
                runtime,
                "-m",
                "pip",
                "install",
                "--disable-pip-version-check",
                "-r",
                ROOT / "requirements.txt",
            ]
        )
        run(
            [
                runtime,
                "-I",
                "-B",
                "-c",
                "from osgeo import gdal; import yaml, tomli_w, defusedxml; print('GDAL', gdal.VersionInfo())",
            ]
        )
        prebuilt = ROOT / "prebuilt/UltraConvert.app"
        app = (
            validate_prebuilt(prebuilt)
            if prebuilt.exists() and not args.build_from_source
            else build_app(build)
        )
        prepared_services = {}
        for mode, path in SERVICES.items():
            service = build / path.name
            workflow(service, mode, app_path=APP)
            prepared_services[path] = service
        run([app / "Contents/MacOS/UltraConvert", "--brand-workflows", *prepared_services.values()])
        # Compile/validate and stage everything before replacing a working installation.
        install_payload(
            [
                (staged_runtime, SUPPORT / ".venv"),
                (ROOT / "src", SUPPORT / "src"),
                (app, APP),
                *[(source, path) for path, source in prepared_services.items()],
            ]
        )
        if SERVICE.exists():
            backup = SUPPORT / "backups" / ("legacy-workflow-" + uuid.uuid4().hex[:8])
            backup.mkdir(parents=True)
            shutil.move(SERVICE, backup / SERVICE.name)
    run(
        [
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            "-f",
            APP,
        ]
    )
    run(["/System/Library/CoreServices/pbs", "-update"])
    inventory = {
        "owner": "UltraConvert",
        "source": str(ROOT),
        "app": str(APP),
        "services": list(map(str, SERVICES.values())),
        "runtime": str(SUPPORT),
        "installed_date": datetime.datetime.now().astimezone().date().isoformat(),
        "source_sha256": {
            p.name: hashlib.sha256(p.read_bytes()).hexdigest()
            for p in (ROOT / "src").glob("*")
            if p.is_file()
        },
    }
    (SUPPORT / "installation.json").write_text(json.dumps(inventory, indent=2) + "\n")
    print(
        f"Installed app: {APP}\nFinder Quick Actions: "
        + ", ".join(path.stem for path in SERVICES.values())
        + f"\nRuntime: {SUPPORT}\n\nNext steps:\n"
        + "1. Open System Settings → General → Login Items & Extensions.\n"
        + "2. Open Finder (the info button), enable both UltraConvert actions, then click Done.\n"
        + "3. Select files in Finder → right-click → Quick Actions → Convert Here with UltraConvert.\n"
        + "4. Choose a format and click Convert. Use Help → Getting Started in the app for guidance.\n"
        + "\nGuide: https://github.com/samuel-zhang01/UltraConvert#readme"
    )


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(f"UltraConvert installation stopped: {exc}", file=sys.stderr)
        print(
            "Fix the issue above, then run the installer again. See README → Troubleshooting.",
            file=sys.stderr,
        )
        sys.exit(1)
