# Install and maintain UltraConvert

[Quick start](../README.md#install) · [Using the app](USAGE.md) · [Guide en français](FR.md)

Choose Homebrew or the manual installer. Use one managed copy to keep Finder shortcuts consistent. The app and its conversion tools are separate downloads.

## Homebrew installation

```sh
brew tap samuel-zhang01/ultraconvert
brew install --cask samuel-zhang01/ultraconvert/ultraconvert
```

The project’s custom tap installs the signed app in Applications, the UltraConvert runtime and the tools it needs. Open UltraConvert once. If you want right-click shortcuts, [enable the Finder actions](USAGE.md#enable-the-finder-actions).

**Already installed in `/Applications`?** Quit the app, then use `brew install --cask --adopt ultraconvert`. Homebrew checks the existing app instead of overwriting a conflicting copy. Keep one app in Applications. A manual `~/Applications` copy should be moved to `/Applications` before adoption.

Use **Check for Updates…** for app updates. Use `brew upgrade ultraconvert-runtime` for the conversion runtime. Existing manual installations retain their working per-user environment. Normal `brew uninstall --cask ultraconvert` preserves preferences, folder rules and converted files. Shared engines and the runtime remain installed. [Tap guide](https://github.com/samuel-zhang01/homebrew-ultraconvert).

To update with Homebrew, finish active work and quit UltraConvert. Run these commands in order.

```sh
brew update
brew upgrade samuel-zhang01/ultraconvert/ultraconvert-runtime
brew upgrade --cask --greedy samuel-zhang01/ultraconvert/ultraconvert
```

Open UltraConvert from Applications afterward. The runtime-first order protects Finder actions when upgrading an older cask. `--greedy` explicitly includes the app even when it has its own updater. Settings and folder rules stay in place. Finish or clear any queued batch before quitting. Homebrew does not perform the in-app updater’s queue restoration.

Normal cask removal also retains Finder actions so upgrades can preserve them. To remove this app’s owned actions as well, use `brew uninstall --zap --cask ultraconvert`. This tap’s optional cleanup still preserves preferences, saved rules, converted files and unrelated Finder actions.

## PDF tools

New installations include [Poppler](https://formulae.brew.sh/formula/poppler) for [PDF conversion](PDF.md). After an in-app update, check **Help → Check Setup…**. If Poppler is missing, upgrade the Homebrew runtime as shown above or rerun the current full installer for a manual installation. If you only need the missing PDF tools, run `brew install poppler`, then check setup again. Text to PDF also uses Calibre, and image conversion uses ImageMagick.

## Manual installer

**Keep the installer folder together.** The script installs the conversion tools alongside the app. Use these steps to install the app, engines and Finder actions.

1. Install [Homebrew](https://brew.sh), including its printed **Next steps**. Open a new Terminal window and confirm `brew --version` works.
2. Open the [latest release](https://github.com/samuel-zhang01/UltraConvert/releases/latest) and choose **one** of the full installers. The release number replaces `VERSION`.
   - **ZIP** — Download `UltraConvert-VERSION-macos-universal.zip` and double-click it to extract the UltraConvert folder.
   - **DMG** — Open `UltraConvert-VERSION-macos-universal.dmg`. Copy the UltraConvert folder into Downloads and eject the disk image.
   - Skip files containing `-update-` for first installs. The automatic source archives are for development.
3. For either download, open Terminal, type `cd ` with a trailing space, drag the folder containing **install.py** into Terminal and press Return.
4. Run the installer.

   ```sh
   python3 install.py
   ```

5. Wait for **Installed app** and **Next steps**. First setup can take several minutes and download substantial dependencies. Then open UltraConvert from Spotlight or Applications.

The native app targets macOS 13+. Hands-on checks run on Apple Silicon/macOS 27. Conversion-engine support may require a newer system. The same universal ZIP contains both CPU versions. [building from source](#build-from-source) is also available. Intel hardware and engine operation are unverified.

## Build from source

Install Homebrew and Xcode 27.3 or newer. The source build needs the macOS 27.3 SDK to compile the queue widget. Check the selected SDK with `xcrun --sdk macosx --show-sdk-version`. The prebuilt app does not require Xcode. Then run these commands.

```sh
git clone https://github.com/samuel-zhang01/UltraConvert.git
cd UltraConvert
python3 install.py --build-from-source
```

The installer accepts macOS’s Python 3.9 bootstrap and provisions Homebrew Python for conversion. New installs use `~/Applications/UltraConvert.app`. Updates reuse the managed copy in `/Applications` or `~/Applications`. Runtime and rules live in `~/Library/Application Support/UltraConvert`.

## Verify a download

Download **SHA256SUMS.txt** and **RELEASE-METADATA.json** from the same [release](https://github.com/samuel-zhang01/UltraConvert/releases/latest) as the installer. Compare the matching filename and checksum. Replace VERSION with your release number.

```sh
shasum -a 256 UltraConvert-VERSION-macos-universal.zip
```

For the installed app, run the following command. Adjust the path for a per-user installation. Check for acceptance and a notarized Developer ID.

```sh
spctl --assess --type execute --verbose /Applications/UltraConvert.app
```

The app includes its notarization ticket. The DMG is separately signed and has no separate notarization ticket.

## Help and troubleshooting

| Problem | First check |
| --- | --- |
| `brew: command not found` | Complete Homebrew’s shell setup, then open a new Terminal window. |
| Terminal cannot find `install.py` | Repeat `cd ` + drag-folder. Choose the folder containing `install.py`. |
| Missing runtime/engine | Open **Help → Check Setup…**. Rerun the current installer if needed. |
| Finder action missing | Check Finder enable switches, select files, and reopen the Finder window. |
| Rule did not run | Check saved/enabled state, Pause, Activity and whether the file predates watching. |
| Some files failed | Right-click a failed file for details or open **Report** if enabled. Other files can still succeed. |
| Several app copies appear | Use the installer’s reported location. Updates reuse the managed app. Build artifacts are not installed copies. |

Reopen **Getting Started…** for the offline guide. [Full usage and troubleshooting](USAGE.md) · [Command-line usage](USAGE.md#command-line).

[Report unresolved bugs](https://github.com/samuel-zhang01/UltraConvert/issues) with app/macOS versions, format pair and relevant error. Redact local paths before sharing reports.

## Repair the conversion tools

First open **Help → Check Setup…**. If the problem is a missing conversion tool or the runtime, finish any active work and quit the app.

For a Homebrew installation, update the runtime using the [upgrade instructions](#homebrew-installation). If it is already current and damaged, reinstall just the runtime and run its test.

```sh
brew reinstall samuel-zhang01/ultraconvert/ultraconvert-runtime
brew test samuel-zhang01/ultraconvert/ultraconvert-runtime
```

For a manual installation, rerun `python3 install.py` from the [full installer folder](#manual-installer). Reopen the app and run **Check Setup…** again.

## Update or remove

From version 1.8 onward, you can update inside the app.

1. Choose **UltraConvert → Check for Updates…**, or open **Settings → Updates** (⌘,) and click **Check for Updates…**.
2. Read the release notes and click **Install Update**. Keep the app open while the download is verified and prepared.
3. Click **Install and Relaunch**. UltraConvert installs the update and reopens with your queued files, selected formats and destination.

Your preferences, saved folder rules and conversion engines are retained. Active conversions and previews finish first. Save or discard any rule edits before updating. If you already have the newest version, the app says **You’re up to date!**.

![A real GitHub update offer with release notes and the Install Update button](images/update-available.png)

![The downloaded update ready for Install and Relaunch](images/update-ready.png)

These screenshots show real update tests. Version numbers change with each release. [Download preparation](images/update-progress.png) · [Restored file queue after relaunch](images/update-restored-queue.png).

![App update settings with daily checks and optional background downloads](images/app-updates.png)

**Settings → Updates** has three options for automatic updates.

- **Automatically check for updates daily** is on by default. Checks run while UltraConvert is open. No separate background monitor is installed.
- **Download updates and install when I quit** is optional and off by default. It downloads verified updates in the background and installs on a normal quit. You can still use Check for Updates to install and relaunch sooner.
- **Include preview releases** is optional and off by default for this full release. Stable releases remain available in either setting.

The Settings screenshots show example preferences. Login, minimized startup and background installation are your choices.

For older versions, engine repairs or manual updates, quit UltraConvert, extract the full installer ZIP (or copy its folder out of the DMG), and run `python3 install.py` from that folder once. Future app updates are available in the menu. Source installs can use `git pull --ff-only` followed by `python3 install.py --build-from-source`. The manual installer backs up old components and rolls back failed component swaps.

In-app updates include the native app and its conversion code. Conversion engines are maintained separately. For a Homebrew installation, use `brew upgrade ultraconvert-runtime` and **Help → Check Setup…**. For a manual installation, rerun the full installer if an engine needs repair. Update checks contact GitHub, but send no input files or saved rules. Sparkle system profiling is disabled.

If an update fails, the existing app remains installed. Try Check for Updates again when online, or use the full installer ZIP. Running from a disk image or a read-only location can prevent updates. Install using the instructions above first.

**Remove a Homebrew installation** with `brew uninstall --cask ultraconvert`. See [Homebrew installation](#homebrew-installation) for details on removing the shortcuts too.

**Remove a manual installation.** Quit the app and run `python3 uninstall.py` from the release/source folder. Owned app, workflows and runtime move to Trash. Shared Homebrew engines and converted files remain.
