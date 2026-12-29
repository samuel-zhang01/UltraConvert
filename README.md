<p align="center"><img src="assets/logo.png" width="92" alt=""></p>
<h1 align="center">UltraConvert</h1>
<p align="center"><strong>One batch. A different format for every kind of file.</strong><br>
Convert audio, video, images, PDFs, documents, maps and data locally on your Mac.</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#convert-your-first-file">First conversion</a> ·
  <a href="#fine-tune-a-video">Video</a> ·
  <a href="docs/PDF.md">PDF</a> ·
  <a href="#convert-from-finder">Finder</a> ·
  <a href="#automate-a-folder">Folder rules</a> ·
  <a href="docs/USAGE.md">User guide</a> ·
  <a href="docs/FR.md">Français</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/converter-dark.png">
  <img src="docs/images/converter.png" alt="Two files in UltraConvert, with WAV set to MP3, PNG set to WebP and both results going beside the originals">
</picture>

<p align="center"><em>One recording, one image, two new files. The originals stay in place.</em></p>

UltraConvert is a native Mac app built with Swift and AppKit. It checks the files you add and shows compatible choices for each category. Conversion runs on your Mac without an account, file uploads or telemetry. Finder shortcuts and folder rules are optional.

> **[New in 2.3.0](https://github.com/samuel-zhang01/UltraConvert/releases/tag/v2.3.0)** · Export PDF pages, fine-tune videos and follow queue progress outside the app. After an in-app update, use **Help → Check Setup…** to check for [PDF tools](docs/INSTALL.md#pdf-tools).

## Install

The app targets **macOS 13 or later**. Some conversion tools may require a newer system. The published universal app is signed with Developer ID and notarized by Apple. Local testing covers Apple Silicon. Intel hardware remains untested.

### Homebrew installation

With [Homebrew](https://brew.sh) installed, open Terminal and run these commands.

```sh
brew tap samuel-zhang01/ultraconvert
brew install --cask samuel-zhang01/ultraconvert/ultraconvert
open -a UltraConvert
```

The [project tap](https://github.com/samuel-zhang01/homebrew-ultraconvert) installs the app in Applications and downloads its conversion tools. Allow a few minutes for the first install. **Already have a copy?** [Adopt it or upgrade it](docs/INSTALL.md#homebrew-installation) to avoid duplicate Finder shortcuts.

### Manual installer

Download **`UltraConvert-VERSION-macos-universal.zip`** from [Releases](https://github.com/samuel-zhang01/UltraConvert/releases/latest). Look for the release number in place of `VERSION`. Skip the file with `-update-` in its name for a first installation. Extract it, keep the folder together and run `python3 install.py` inside it. The DMG contains the same folder. Both methods need Homebrew. The smaller **update** ZIP assumes the conversion tools are already installed.

[Step-by-step installation](docs/INSTALL.md#manual-installer) · [Build from source](docs/INSTALL.md#build-from-source) · [Verify a download](docs/INSTALL.md#verify-a-download)

## Convert your first file

Try this with one file or follow the screenshot with both samples. Save [Tone.wav](https://raw.githubusercontent.com/samuel-zhang01/UltraConvert/main/examples/Tone.wav) and [Colour.png](https://raw.githubusercontent.com/samuel-zhang01/UltraConvert/main/examples/Colour.png) to a writable folder. If a sample opens in your browser, use **Save As**.

1. **Add files.** In **Getting Started**, click **Add Files…** (⌘O). Or click **Done** and drop the files into the queue. Check that you see one audio file and one image.
2. **Choose formats.** Pick **MP3** for audio and **WebP** for images. **Review formats** lists all your choices. The example sets **Custom quality** to **192 kb/s** for audio only. You can leave it off.
3. **Destination.** Choose **Beside source files** and click **Convert 2 Files**. Click **Show Results** to find `Tone.mp3` and `Colour.webp` in Finder.

Existing names get a number. **Clear Queue** leaves your files on disk. Click **Undo Clear** before adding more files to bring the list back. The app checks the files again.

For a single export folder, click **Choose Folder…**. Each batch gets a fresh folder there. **Save as Default Folder** makes that location available next time. Before sharing an entire batch folder, check its report for local file paths. You can turn off **Save a conversion report** in **Batch options** (⌘B) before converting.

<details>
<summary><strong>See the first-run guide and keyboard shortcuts</strong></summary>

![Getting Started with the three steps for a first conversion](docs/images/getting-started.png)

Open **Help → Getting Started…** any time. Press **⌘1–4** to switch topics, **⌘I** to show tips and **Escape** to close the guide. Back in the converter, **⌘Return** uses the displayed destination. **⇧⌘Return** asks for a folder and begins conversion after you choose it.

</details>

## Check the size before converting

Try [Colour.png](examples/Colour.png) with **WebP** selected. Click **Estimate Size…** to measure the default output. To adjust compression, turn on **Custom quality** and move the slider toward **Smaller file** or **Higher quality**.

| What you’re converting | How to check the size |
| --- | --- |
| Audio | Turn on **Custom quality** and drag the slider. The estimate uses the track duration and target bitrate. |
| One image | Click **Estimate Size…** to measure a temporary copy. |
| One video | Click **Estimate Size…** to sample up to 12 seconds. The full video can differ. |

After changing image or video quality, click **Estimate Again…**. The estimate leaves the destination untouched. To recompress a file in the same format, turn off **Skip files already in target format** under **Batch options**. [Supported formats and limits](docs/USAGE.md#quality-and-estimated-sizes)

<details>
<summary>See a WebP estimate at quality 75</summary>

![WebP at quality 75, with a measured estimate of 180 bytes for the 510-byte sample](docs/images/image-estimate.png)

</details>

## Fine-tune a video

Choose **MP4**, **MOV**, **M4V** or **MKV** and click **Video Options…**. For a smaller, silent copy of a screen recording, try **720p**, **24 fps** and **No audio**. Click **Apply**, check the summary and estimate the size before converting. Leave **H.264** selected for broad compatibility.

![Video Options for an MP4 export with HEVC, a 720p limit, up to 24 fps, very fast encoding and no audio](docs/images/video-options.png)

These settings apply to the videos in this queue. **Retry Failed** keeps your choices. **Restore Defaults** resets them. [How each video setting works](docs/USAGE.md#video-options)

## Work with PDFs

- **PDF → PNG or JPEG** saves one image per page. A multipage document gets one folder with numbered images.
- **PDF → TXT** extracts existing text. Check for hidden text before sharing. Scans may require OCR in another app.
- **Image or TXT → PDF** creates a separate PDF for each input file. A multipage TIFF stays together.

[PDF examples, setup and limits](docs/PDF.md) · [Plain text and ebook formats](docs/USAGE.md#formats)

## Follow a conversion

Longer manual jobs show a count or percentage in a Live Activity or the menu bar. File names stay private. To hide it, open **Batch options** (⌘B) and turn off **Show progress outside UltraConvert**. After a successful export, **Return** shows the results in Finder. **Convert Again** starts another copy.

## Convert from Finder

Select files, right-click and choose **Services → Convert Here with UltraConvert — Choose Format…**. Pick a category and a format, then click **Review Conversion**. You can still change your mind before clicking **Convert**.

<p align="center"><img width="600" src="docs/images/finder-picker.png" alt="Finder format chooser with category, format, usage advice and Review Conversion"></p>

| For this task | Choose from the right-click menu |
| --- | --- |
| Save beside each original | Quick Actions → Convert Here with UltraConvert |
| Use your saved folder | Quick Actions → Convert to Destination with UltraConvert |
| Start with MP3 selected | Services → Convert to MP3 with UltraConvert |

**Picked MP3 for a recording and a photo?** The recording keeps MP3. Open **Review formats**, jump to **Images** and choose an image format. **Convert** becomes available once every group has a compatible choice. [See the mixed selection](docs/USAGE.md#when-a-format-doesnt-fit)

Missing a shortcut? Open **Settings → Finder** in UltraConvert. Use **Install or Repair** for Quick Actions or **Refresh Shortcuts** for Services. Then [enable the shortcuts in System Settings](docs/USAGE.md#enable-the-finder-actions).

## Automate a folder

Turn new recordings into MP3s as they arrive. Start with a spare folder and a copy of a recording.

![Folder Rules with two ordered actions that convert a recording to MP3 and rename the result](docs/images/folder-actions.png)

1. Open **Folder Rules → ＋ New Rule… → Audio → MP3**. Choose a folder for incoming recordings and a separate output folder outside all watched folders.
2. Keep the **Convert** action. To get `Interview-mp3.mp3` from `Interview.wav`, add **Rename** after it and enter `{name}-{format}`. Leave the original in place.
3. Use **Preview a File…** to inspect the plan. Scroll to the top, check **Enable this rule after saving**, click **Save Rule** and wait for the initial scan. Drop a new recording into the inbox and check **Activity**.

Only new or changed files run automatically. **Run Existing Files…** applies enabled rules to files already there. Rules keep originals by default. Review any **Archive** or **Trash** option carefully before approving it. [Rules, priorities and recovery](docs/USAGE.md#folder-rules)

## Startup and settings

Enabled rules keep running when you close the window. Quit UltraConvert to stop watching. To start quietly, turn on **Launch at login** and **Start without a window at login** in [Settings → General](docs/images/settings.png). Choose **Open Converter** from the UltraConvert menu bar icon to bring the window back.

The interface follows your Mac’s language. [Switch UltraConvert to French](docs/FR.md#choisir-la-langue) without changing your other apps.

## Supported formats

[Explore all 64 format names](docs/USAGE.md#formats) across seven categories. You can also extract audio from video with a soundtrack. Read the [preservation limits](docs/USAGE.md#preservation-limits) before converting files with multiple tracks, complex layouts or important metadata.

## Help and troubleshooting

| What happened | What to try |
| --- | --- |
| Convert is unavailable | Review each category. If all files match the target, pick another format or turn off **Skip files already in target format** in **Batch options**. |
| A file failed | Select the file and press **Space**. In a saved **Report**, click **Show Issue** for one problem or **Next Issue** for several. **Retry Failed** reloads just the failed files. |
| A file changed after I added it | Check the current file and any companion files. Select them again before converting. |
| A conversion tool is missing | Run **Help → Check Setup…** and follow the [repair steps](docs/INSTALL.md#repair-the-conversion-tools). |
| You can’t find an output | Click **Show Results**. [Check the destination and companion files](docs/USAGE.md#choose-where-results-go). |

[More troubleshooting](docs/USAGE.md#troubleshooting)

## Update or remove

Choose **UltraConvert → Check for Updates…** for the app. For a Homebrew upgrade, finish the batch, save rule edits and quit the app first. Update the runtime before the app.

```sh
brew update
brew upgrade samuel-zhang01/ultraconvert/ultraconvert-runtime
brew upgrade --cask --greedy samuel-zhang01/ultraconvert/ultraconvert
```

[Automatic updates, repairs and removal](docs/INSTALL.md#update-or-remove) · [Release notes](CHANGELOG.md)

## Development and verification

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Interface reviews](docs/UX-AUDIT.md) · [Local checks](docs/local-ci.md) · [2.3.0 preview checks](docs/audits/2.3.0-preview.md) · [Conversion tests](docs/audits/2026-12-22-formats.md) · [Release evidence](evidence/releases) · [Signing and distribution](docs/MACOS-RELEASE.md)

## Licence and upstream source

[MIT licence](LICENSE) for the original code and artwork. [Sparkle](https://github.com/sparkle-project/Sparkle) provides signed updates. Its licence ships in the app. The separately installed [conversion tools](research/REVIEW.md) retain their upstream licences.
