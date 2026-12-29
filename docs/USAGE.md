# UltraConvert usage guide

[Guide en français](FR.md) · [Back to the quick-start README](../README.md) · [Installation](../README.md#install)

## Your first conversion

Start in the app. Finder shortcuts are optional.

1. Open **UltraConvert** from Spotlight or Applications. The first-use **Getting Started** guide explains conversion, Finder, folder rules and startup; you can reopen it from the main window or **Help → Getting Started**.
2. Click **Add Files…** (⌘O) in Getting Started. To drag files instead, click **Done** and drop them into **1. Add files**. UltraConvert recognises their contents and shows compatible targets.
3. In **2. Choose formats**, pick an output for each category. The advice below each choice explains uses and tradeoffs; for example, MP3 is widely compatible compressed audio, while FLAC is lossless.
4. Review **3. Destination**. **Beside source files** keeps ordinary results beside each original; **Choose Folder…** selects an output folder.
5. Click **Convert**. **Show Results** reveals the new files; **Report** explains failures or skipped files. Originals and existing outputs are kept.

In Getting Started, use **⌘1–4** for topics and **⌘I** for tips. Press Escape to return to the converter. [See the guide](images/getting-started.png).

## Check your results

Click **Show Results** to reveal the files in Finder. If you saved a report, click **Report** to read it.

![Report for Tone.wav and Colour.png with the output paths and advice about audio tracks](images/conversion-report.png)

The report above uses the two [example files](../examples) with neutral folder names. This separate run used Custom quality for both files. The [README example](../README.md#convert-your-first-file) changes only the audio quality.

For one failed file or unreadable report, click **Show Issue**. For several, click **Next Issue** to move through them. After the last one it returns to the first. Press **⌘F** to search for part of a filename or error. Press **Escape** once to hide search and again to close the report.

![Next Issue highlights a file that changed after review](images/report-issues.png)

Report text stays local. Review paths before copying or sharing it.

## Enable the Finder actions

1. Open **System Settings → General → Login Items & Extensions**.
2. Scroll to **Extensions**. Find **Finder** and click its **ⓘ** information button.
3. Turn on **Convert Here with UltraConvert** and **Convert to Destination with UltraConvert**.
4. Click **Done**. Select a supported file in Finder, right-click and open **Quick Actions**.

On older macOS releases, look in **Extensions → Finder**. You can reach Login Items & Extensions from **UltraConvert → Help → Finder Action Settings**; then open the Finder list. [Apple's Quick Action guide](https://support.apple.com/en-gb/guide/automator/aut73234890a/2.10/mac/15.0) explains the system feature.

Both workflows carry UltraConvert's logo as a custom Quick Action image and Finder document icon. The logos have been verified beside both enabled actions in macOS 27's Finder Settings list. Other permission dialogs decide their own layout and may identify the Automator runner rather than the app. UltraConvert's app bundle also includes its branded icon for surfaces that show app identities.

For ordinary use, select files or folders through the native pickers and respond to any macOS access prompt for the location you chose. **Full Disk Access and Accessibility are not setup requirements.** If a folder-access prompt was denied, check **System Settings → Privacy & Security → Files & Folders** for the named requester. Do not enable unrelated permissions to make an icon appear.

In UltraConvert, open **Settings → Finder**. Use **Install or Repair** for Quick Actions. For Services, use **Refresh Shortcuts** and then **System Settings → Keyboard → Keyboard Shortcuts → Services** to enable the shortcuts you use.

Once comfortable, select files in Finder → right-click → **Quick Actions → Convert Here with UltraConvert** for the same review flow, or **Convert to Destination with UltraConvert** for your saved output folder.

For a mixed selection, one format selector appears for each detected category. Open **Review formats** to see every choice at once and jump to a category in the list. For example, photos → WEBP, audio → OPUS, documents → DOCX and GIS → GPKG can share one batch. A video with a soundtrack can also become an audio file, such as MP4 → MP3 or Opus. Unsupported files are identified; valid files can still be converted.

You can also open **UltraConvert** from Spotlight or Applications, drag files into the queue or click **Add Files…**, and use the same controls. Adding files appends to the queue and ignores repeats. Select queue rows and click **Remove Selected** (or press Delete); **Clear Queue** empties the queue. Click **Undo Clear** before you add another file to check those files again and restore available choices. These actions do not delete your original files. **Help → Getting Started** works offline. The full guide opens this detailed usage guide in your browser.

Batches accept up to **1,000 files**. Content probing recognises many misleading extensions; ambiguous plain text still needs an extension hint. Select a Shapefile's `.shp` file with its matching `.dbf`, `.shx` and optional `.prj` nearby. Selecting those sidecars together produces one dataset conversion.

For a common format, right-click → **Services → Convert to … with UltraConvert**. PNG, JPEG and WebP appear for images; MP3 and Opus for audio/video; MP4 for movies. macOS filters these shortcuts by the file type known to Finder. They open the app with that format selected and **Beside source files** chosen. Review the batch, then click **Convert**. A preset that does not suit every selected file leaves Convert disabled until you explicitly choose compatible per-category formats. They reuse an idle app window; if a batch is busy, wait or cancel before trying again. The two general Quick Actions open a fresh window with their chosen destination mode.

### When a format doesn’t fit

An MP3 shortcut can apply to a recording but cannot turn a photo into audio. Choose **Review formats**, jump to **Images → Choose…**, then pick WebP. The audio format stays set to MP3. Review every remaining group before converting.

![Reviewing a WAV and a PNG together with MP3 selected for the audio and an explicit image choice required](images/review-formats.png)

If a format shortcut is missing, check **System Settings → Keyboard → Keyboard Shortcuts → Services** and enable the named UltraConvert shortcut. For a misleading extension or a mixed selection that Finder cannot categorise, use the general Quick Actions or Add Files; content inspection still runs in the app.

For the full format list, use **Services → Convert Here with UltraConvert — Choose Format…**. Pick Audio, Video, Images, Documents, Geospatial, Structured data or PDF, choose a format and click **Review Conversion**. The initial category is a suggestion based on the filenames. You can switch categories without losing your choices in that picker. The app recognises the selection and checks compatibility before you click Convert. In the app, right-click a queue row → **Review Only Selected Files Here as → category → format**; only formats compatible with every selected file are shown. This prepares the selected files for review; click Convert to start.

macOS does not expose nested submenus through Quick Actions or Services. [Apple documents that Services have no submenus](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/properties.html). A custom nested Finder menu would require a separately enabled Finder Sync extension scoped to selected folders; UltraConvert uses supported Services and the grouped picker.

## Choose where results go

| Choice | What happens |
| --- | --- |
| **Convert Here with UltraConvert** / **Beside source files** | Places ordinary converted files directly beside their originals, without a batch folder. Files from different folders stay beside their respective sources. |
| **Convert to Destination with UltraConvert** / **Saved destination** | Starts with your saved default folder, initially `~/Downloads/UltraConvert`. All results go into one fresh batch folder there. |
| **Choose Folder…** or **Choose destination…** | Opens a folder picker. Select or create a folder, click **Open**, then click **Convert**. Cancelling the picker starts no conversion. |

The bottom conversion bar always shows the current save location. **Review Location** jumps to step 3 without changing your choice, even when that section has scrolled out of view.

To change the default, click **Choose Folder…**, select a folder, then click **Save as Default Folder**. The path displayed below the controls confirms where outputs will go. **File → Open Default Destination** opens the saved folder in Finder.

For **Convert Here**, an existing output name gets a numbered suffix, such as `Recording (2).mp3`. Formats requiring multiple companion files or linked media use one adjacent folder, such as `Note-html`, to preserve their references. Destination conversions create a fresh batch folder. Existing outputs and originals are never overwritten. UltraConvert remembers your output formats and options for the next run; the Finder action sets the initial destination mode for that window.

## Startup and Finder settings

Open **UltraConvert → Settings…** or press **⌘,**.

- **Launch at login:** off by default. Turning it on asks macOS to open the app at your next login. The status reflects macOS's current state, including any approval needed in **Login Items**. Turning it off unregisters the login item. Finder conversion works with this option off.
- **General → Start without a window at login:** off by default and available when Launch at login is enabled or awaiting macOS approval. At a login launch the converter stays closed. Its menu bar icon remains available even without rules, with Open Converter, Settings and Quit. Opening files or restoring an app update takes precedence and shows the window. Disabling login retains the minimized preference for next time.
- **General → Folder-rule startup → Open quietly with active folder rules:** retains the older optional startup behavior when rules are running. Explicitly opening files still shows the converter.
- **Finder → Repair Quick Actions automatically:** on by default. Opening an installed app from Applications checks/repairs its two owned Quick Actions. Turning it off leaves existing actions available and stops automatic registration.
- **Finder → Install or Repair:** restores the two owned workflows and points them at this app's actual location. It preserves earlier owned workflows in backups and refuses unrelated actions. Wait for any conversion to finish first.
- **Finder → Refresh Shortcuts:** registers this app and refreshes its preset shortcuts and the all-format Choose Format service.
- **Finder Settings… / Services Settings…:** open the relevant macOS settings pane. For Services, open **Keyboard Shortcuts → Services** and enable the named shortcuts. Registration does not change macOS's enable switches.

General, Updates and Finder use a native toolbar. The selected pane is remembered. Repair/refresh results appear in their own section; disabled options explain what must be enabled first.

## Quality and estimated sizes

For a single supported image or video, click **Estimate Size…** even at the default settings. To adjust compression or estimate audio, enable **Custom quality**. Each source category has an independent slider. Leaving it off preserves the existing encoder profiles. Quality runs from 1 (smaller) to 100 (higher quality), using each codec’s native quality or bitrate setting; it is not a percentage of the original file’s size, and 100 does not guarantee losslessness.

Supported custom images: JPEG/JPG, WebP, AVIF and HEIC. Supported custom audio: MP3, AAC/M4A, Opus, OGG and WMA. Most video formats use custom quality; GIF and MXF keep their fixed profiles. Lossless and document/data/geospatial targets keep their standard profiles.

| Selection | How the estimate works |
| --- | --- |
| Audio | Drag the slider. UltraConvert uses the total known duration and target bitrate. When extracting from video, it prefers the first audio track’s duration if available. If the duration is unknown, the estimate may be unavailable. |
| One image | Click **Estimate Size…**. The app converts a temporary copy at the current setting, totals any frames exported as separate images and removes the temporary files. |
| One video | Click **Estimate Size…**. UltraConvert encodes up to 12 seconds of samples. A video with very different scenes can produce a different final size. |

![Estimate for Colour.png converted to WebP using a temporary copy](images/image-estimate.png)

Image and video estimates need one eligible source in the category. Try a single file if the estimate is unavailable. Click **Estimate Again…** after changing quality. A measurement can take time and temporary disk space. **Cancel** stops it without starting a conversion.

Custom media profiles use 48 kHz audio to avoid unsupported bitrate combinations on low-rate voice notes. Channel layout depends on the [output format](#preservation-limits). Some formats mix surround sound down to stereo. Raising quality cannot recover detail already missing from a source.

**Skip files already in target format** skips re-encoding even when custom quality is enabled. Turn it off to recompress an existing MP3/JPEG/etc. Manual conversions continue to keep originals. Folder rules retain their existing encoder defaults; these sliders apply to manual batches.

**Will skip** marks files already in the selected format. The Convert button counts only pending files and stays disabled when every file matches. Change the target or open **Batch options** and turn off **Skip files already in target format**. After a conversion, the report for the last run stays available while the queue previews your next settings.

The quality panel excludes skipped files from estimates. Estimated sizes include the original size and an approximate smaller/larger comparison. The actual size can differ. Short audio clips can be larger than their bitrate estimate because of file overhead.

## Video options

Choose MP4, MOV, MKV or M4V for a video. Click **Video Options…** and review the choices before pressing **Apply**. **Cancel** discards edits. **Restore Defaults** takes effect when you click **Apply**.

| Control | How to choose |
| --- | --- |
| Video codec | H.264 is the default. HEVC (H.265) can produce smaller files but needs a compatible player and FFmpeg with libx265. |
| Maximum resolution | Keep the original or fit the picture within 480p, 720p, 1080p, 1440p or 2160p. The box turns for portrait video. Smaller sources stay small. |
| Maximum frame rate | Keep the original timing or set a ceiling of 24, 25, 30, 50 or 60 fps. A slower source stays slower. |
| Encoding speed | Fast is the default. Very fast can save time. Medium or Slow can reduce size at a given quality. |
| Audio | Keep the first audio stream as AAC or choose **No audio** to mute every video in this group. |

![A video estimate and the applied options in the format column](images/video-estimate.png)

The options belong to this queue. Adding or removing files, undoing Clear or retrying a failure keeps the choices for the same eligible target. A fresh queue starts with default video options. The separate quality slider can remember a value. Changing the options invalidates the old estimate. Coding very large frames with Slow HEVC can exceed the 30-second limit per sample. Try a faster setting or convert without an estimate.

## Following progress

A manual conversion lasting over a second can display progress outside the window. For one audio or video encode the percentage follows the encoder when timing is known. For batches the count includes processed failures and skipped files. Check the final queue for individual outcomes. File names and paths are excluded from this display.

On macOS 27.3 or later the system can show a Live Activity in the menu bar or Dynamic Island on supported Macs. If the app cannot start one it uses its menu bar item. Turn off **Batch options → Show progress outside UltraConvert** to disable both for manual jobs. The folder watcher keeps its own menu controls.

Once results are available after success, press **Return** to show them in Finder. Click **Convert Again** to repeat the conversion. Changing the plan returns the default action to **Convert**.

## Folder rules

Use the stage buttons above the pieces to jump to Inbox, Match, Actions, Output or Original. The footer stays available while the canvas scrolls.

![Ordered Convert and Rename blocks with aligned controls](images/folder-actions.png)

1. Open **Folder Rules…** in the converter, or **UltraConvert → Folder Rules…**.
2. Choose a template from **＋ New Rule…**: **Audio → MP3**, **Images → WebP**, **Data → YAML**, or a blank rule. New rules start as disabled drafts.
3. In the orange **WHEN** puzzle piece, choose an inbox. **Arrival Options…** reveals **Include subfolders** and the stable-file wait (2–120 seconds). Files must stop changing for that time before they run.
4. In the blue **IF** piece, choose **ALL** or **ANY** and add detected format/category or filename conditions. Recognition uses file content where possible. Filename tests are case-insensitive and include the original extension. **MATCH** follows the action stack; **NO MATCH** tries the next eligible enabled rule. If none matches, the file stays unchanged.
5. Use **ADD AN ACTION BLOCK → Convert / Rename** to extend the purple/pink action stack. Drag a block's grip above or below another action to snap it into place, or use its **Move Up/Down** buttons. Actions run top to bottom. Rename accepts `{name}`, `{format}` and `{date}` without an extension. Each block shows a live filename illustration; `{format}` uses the format at that step, so renaming before converting can produce a different name. Preview a real file to check its actual plan. Sequential conversions support single-file results; companion bundles need one conversion block.
6. In **SAVE**, choose an existing output folder outside every enabled watch folder. Results are direct files unless companion resources need one folder. Name collisions get numbered suffixes.
7. Leave **Keep original in inbox** selected, or explicitly choose **Move original to archive** / **Send original to Trash** and check the acknowledgement. Changing the policy or inbox requires fresh approval. Changing the archive folder also resets archive approval. Archive folders must also stay outside watch folders. These actions happen only after successful publication and a source-integrity check; failure/cancellation/changed-source cases keep the original. GIS and document originals must be kept because they may have companion files. They also need a conversion block when routing to preserve those companions. Trash is recoverable through Finder. If a source name is replaced during a failed final action, the earlier original is retained in a hidden recovery folder; Activity identifies its full path. Copy that path into Finder’s Go → Go to Folder to recover it without replacing the new file.
8. Click **Preview a File…** and choose an inbox file. This only recognises it and shows a plan; it changes no files. Use **Cancel Preview** or **Escape** to stop it. Editing or switching a rule invalidates an in-progress test, so old results cannot appear as the current plan. Test previews also refuse linked/changed sources and unsafe document/GIS original actions. Use **View Preview Details…** for the full source/output/archive paths and original-file consequence, even when the summary is long. Editing invalidates completed details. Check the plan, turn on **Enable this rule after saving**, then click **Save Rule**.
9. Add a new file to the inbox. **Activity** shows outcomes and offers **Reveal Output**. **Details…** opens the full selectable message, paths and recovery instructions. At most 200 local activity entries are retained.

Rules run top to bottom: the first matching enabled rule handles each file. **Move Up/Down** changes priority. **Duplicate** creates a disabled copy. Rule edits take effect only after saving. When leaving an edited rule, choose **Save Changes**, **Keep Editing** or **Discard Changes**. Discard restores the saved rule; a failed save keeps the editor open. Saving changes to enabled rules, resuming or restarting establishes a fresh baseline: files already present wait until they change or you explicitly run them. **Run Existing Files…** becomes available when the watcher finishes its initial scan. It queues current files using the saved rules, including their original-file policy, and reports the actual accepted count. Requests respect the 1,000-file total queue capacity, skip already queued/running files, and prioritise files not yet handled during the current watching session. Run it again after completion to reach remaining files in larger inboxes. A conversion failure keeps the original and does not try a lower-priority rule. Pause persists across app restarts. Pausing ignores arrivals until resumed; it does not build a hidden backlog.

The menu bar icon offers **Open Converter**, **Folder Rules**, **Pause/Resume**, **Settings** and **Quit**. Closing the converter keeps enabled rules running. **Quit UltraConvert** stops watching and waits for an active automation conversion to cancel. Enable **Launch at login** in Settings if you want watching to resume when you sign in. A second UltraConvert instance can perform manual conversions but cannot run another watcher on the same rules.

Automation watches only folders you select. Hidden/temporary files, symlinks, hard links and package contents are skipped. Limits are 32 rules, 12 conditions and 8 steps per rule, 20,000 observed files, 40,000 recursive traversal entries and 1,000 queued candidates. Use a small inbox rather than your entire home or library. Files arriving while the app is closed are not automatically processed at restart. Use Run Existing Files when you intend to process them.

The watcher uses native filesystem events. It has **no polling timer or conversion engine process while idle**; one automation file converts at a time, and new automation jobs wait while a manual batch is busy. Conversion CPU/RAM depends on the engine and input; large media/GIS files can still be expensive. Rules and bounded activity are stored locally in `~/Library/Application Support/UltraConvert/Automation/`; they can contain folder paths, so review them before sharing.

## Useful controls

- **Skip files already in target format:** matching files stay at their original location and are recorded as skipped. They are not copied to the output folder.
- Expand **Batch options** to choose whether to skip matches, open results, save reports or convert several files at once.
- **Save a conversion report** is on by default. Turn it off before converting to skip writing the JSON report in either location. The app remembers the choice when a conversion starts. Use the queue to inspect results and right-click a failed file to copy its error details. This choice leaves earlier reports and folder rule activity in place. Check the report for local paths before sharing a destination folder. If a report cannot be saved, the app shows a warning and keeps completed outputs.
- **1–4 files at a time:** converts that many files at once. Two is the default. Use one for large media or GIS inputs to reduce memory pressure; four can help batches of small files.
- **Open results when finished:** reveals converted files for Convert Here, or opens the destination batch folder, after completion.
- **File-row right-click:** choose a target through **Review Only Selected Files Here as → category → format**, reveal the original, reveal its converted result, copy file names or error details, or remove the selected rows from the queue. Removing rows keeps the files on disk.
- **Retry Failed:** loads only failed files, recognises them again and lets you review formats/destination before another conversion.
- **Cancel**, Escape, closing the window or quitting during conversion asks whether to keep converting or cancel. Completed outputs stay on disk. If reporting is enabled, check the partial report when available.
- **Changed files** need fresh review. The app compares file identity, size and modification time, including known companion files for supported map formats. Use **Retry Failed** to check what changed. Finish saving or syncing files before converting.
- **Show Results** can select multiple files in up to eight folders at once. For a larger spread, select a smaller group in the queue, right-click and choose **Show Converted File**.
- **Report:** opens a read-only native window with per-file outcomes, full errors, preservation notes and file locations. **Copy Report** copies that readable text locally; redact paths before sharing it. **Reveal Report…** selects the original JSON report in Finder. Convert Here keeps reports under `~/Library/Application Support/UltraConvert/Reports/` to avoid cluttering your source folders. Destination batches keep `conversion-report.json` in their batch folder.
- **File → Copy Result Summary:** copies counts for the last completed batch, without source paths.
- **Help → Check Setup…:** checks installed engine versions, Python/GDAL imports, native icon tools and workflow files locally. It does not inspect your selected files, upload a report or confirm Finder's enable switches. **Copy Setup Report** is optional.
- **Keyboard:** ⌘O adds files. In the converter, ⌘Return uses the displayed destination. ⇧⌘Return chooses a folder and converts. ⌘B expands or collapses Batch options. Ordinary Return activates Convert. ⌘Z / ⇧⌘Z undo/redo text edits; ⌘X cuts selected text; ⌘W closes the current window with its normal unsaved-change guard. Escape cancels the format chooser or an active rule test.
- **Geospatial CRS:** enter the known input coordinate system, for example `EPSG:4326`, when required. Bare WKT needs a known CRS; do not guess one.

File rows preview the source → target format. Unsupported and failed files have concise labels, with details available by selecting a row and pressing Space or double-clicking the row. **Copy Error Details** copies the original diagnostic. A skipped-only batch keeps Report available and hides Show Results.

The file queue and output-format list scroll independently. The conversion bar keeps progress, Convert, Cancel and completed-batch actions visible. Expand **Batch options** for less frequently used controls; the main area scrolls on smaller screens. File and folder pickers remember useful starting locations. On macOS 26+, the action bar uses native Liquid Glass; older systems use a native material fallback.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| `brew: command not found` or installer asks for Homebrew | Complete Homebrew's printed shell setup, open a new Terminal window, and retry `brew --version`. |
| `can't open file … install.py` | Terminal is in the wrong folder. Repeat the `cd ` + drag-folder step; the folder must contain `install.py`. |
| App blocked by macOS, or prebuilt has the wrong architecture | Run `python3 install.py --build-from-source` in the release folder after installing Command Line Tools. Use the universal package when available; otherwise build from source on Intel. |
| Quick Actions missing | Check both Finder switches above. Select files, not a directory or empty space. Reopen the Finder window; if still absent, quit UltraConvert and rerun its installer. The app's **Add Files** works independently of the menu. |
| Missing runtime, engine, or GDAL import error | Run **Help → Check Setup…**. Quit the app, then [repair the Homebrew runtime or rerun the manual installer](INSTALL.md#repair-the-conversion-tools). |
| Permission denied for output/source folder | Choose a folder you can access with the native picker. Check the named requester in macOS **Files & Folders** permissions if you denied its prompt. |
| Folder rule did not run | Check enabled/saved state, Pause status and Activity. Only new/changed arrivals run by default; use Run Existing Files for older files. Input/output/archive folders must remain available. |
| Original action failed after conversion | The output is kept and the original is restored when possible. Activity gives a recovery path if its earlier name is occupied; hover/copy the full details and use Finder’s Go to Folder. |
| Some files failed | Open **Report** and read each file's error. Other files can succeed. See the preservation limits below for format-specific restrictions. |
| Valid but very large/unusual file is rejected | Resource and parser limits are deliberate. Try a smaller input or use the underlying engine directly; changing jobs does not bypass an input-size limit. |
| Unknown CRS / WKT refused | Supply the correct source CRS, or keep a matching `.prj` / SRID with the source dataset. |
| Report cannot find a report | The output folder may have been moved or removed. Use **Show Results**, or locate your batch under the displayed destination. |

For an unresolved issue, [open a GitHub issue](https://github.com/samuel-zhang01/UltraConvert/issues) with your app version, macOS version, format pair and relevant error. Review/redact conversion reports before sharing: they contain local paths and diagnostics. Setup checks are availability checks; they do not prove every codec or file will convert.

## Formats

Every listed entry passed a representative round trip. Videos with a soundtrack can become audio. Images and plain text can become PDFs. A PDF can become PNG, JPG, JPEG or TXT. [PDF limits and examples](PDF.md) This is not a claim that every codec, malformed file, GIS schema, or document layout is supported.

| Category | Input and output formats |
| --- | --- |
| Geospatial | geojson, gpkg, shp, kml, kmz, gpx, gml, wkt |
| Images | png, jpg, jpeg, heic, webp, tiff, bmp, ico, icns, avif |
| Documents and ebooks | docx, odt, rtf, md, html, tex, epub, mobi, azw3, txt |
| Portable documents | pdf |
| Video | mp4, mov, webm, mkv, avi, gif, m4v, 3gp, flv, ts, mts, m2ts, wmv, ogv, mpg, mpeg, mxf, vob |
| Audio | mp3, wav, flac, aac, m4a, ogg, wma, aiff, alac, opus, ape, wv |
| Structured data | json, yaml, yml, plist, toml |

Rules created before 2.3 keep their old input scope. To add PDF or TXT, use **Detected format is** and choose that format explicitly. A new rule can match either file type by name. Preview the rule with a sample before enabling it.

A folder rule for PDFs must keep the original. Make a page-image conversion the last conversion in the rule, because multiple images stay together in one folder. You can still rename that folder.

### Preservation limits

**Compatibility notes**

- For surround inputs, MP3, WMA, WMV, MPG, MPEG, VOB and 3GP use a stereo mix. Choose FLAC or WAV to keep compatible multichannel audio. APE is offered for mono and stereo sources only.
- An export that loses its expected audio or produces a severely shortened video can be refused. Check the source timestamps before retrying. Folder rules cannot extract audio after converting to GIF.
- GPX requires separate layers for points and routes or tracks. Split mixed layers before converting. An embedded WKT SRID takes precedence over the fallback source CRS.
- See [format verification](audits/2026-12-22-formats.md) for the tested cases and the limits of those checks.

**General limits**

**Images:** multi-page TIFF is retained for TIFF output; a single-image target may keep only the first page. Lossy targets change pixels. ICNS uses native icon tooling. Colour profiles and metadata are not guaranteed.

**Documents:** structural conversion, not exact page-layout preservation. Local image resources must be inside the source folder; missing, remote, or escaping resources are refused. HTML/Markdown/TeX exports bundle supporting images in the result folder. TeX is parsed, never executed. DRM-protected ebooks are unsupported.

**Media:** explicit compatibility profiles transcode the primary video/audio streams. Extra tracks, subtitles, metadata, HDR, and chapter structure are not guaranteed. GIF has no audio. ALAC writes an M4A container; APE encoding uses Monkey's Audio.

**GIS:** GeoPackage layers and Shapefile sidecars are handled as datasets. WKT has attribute/CRS sidecars; bare WKT needs `--source-crs`. Unknown CRS is refused for geographic exports. Polygon-to-GPX is refused. Legacy target formats can constrain field names, attributes, and geometry types. Output feature counts are checked, not every attribute value.

**Configuration:** safe parsing and typed round-trip comparison reject duplicate keys and unrepresentable values instead of silently changing them. Binary PLIST input works. Limits apply to size, nesting and YAML aliases.

## Command line

Start in the folder containing your source files. Replace the examples with your filenames. Quoting paths keeps spaces intact. The `--` separates filenames from options.

### Homebrew

The runtime installs `ultraconvert-engine`. The first command only checks the input. The others create new files.

```sh
ultraconvert-engine --inspect -- "photo.png"
ultraconvert-engine --here --to webp -- "photo.png" "another.jpg"
ultraconvert-engine --output "$HOME/Downloads" --to opus -- "clip.mp4" "tone.wav"
ultraconvert-engine --here --jobs 2 --skip-same --to yaml -- "settings.json"
```

### Manual installer

Use the installed Python environment so GDAL and the pinned parsers are available.

```sh
UC_PY="$HOME/Library/Application Support/UltraConvert/.venv/bin/python"
UC_ENGINE="$HOME/Library/Application Support/UltraConvert/src/convert.py"
"$UC_PY" "$UC_ENGINE" --here --to webp "photo.png" "another.jpg"
"$UC_PY" "$UC_ENGINE" --output "$HOME/Downloads" --to opus "clip.mp4" "tone.wav"
"$UC_PY" "$UC_ENGINE" --here --jobs 2 --skip-same --to yaml "settings.json"
"$UC_PY" "$UC_ENGINE" --inspect "photo.png"
"$UC_PY" "$HOME/Library/Application Support/UltraConvert/src/diagnostics.py"
```

For an HEVC export with no audio, set the same options for the estimate and the conversion. Omit `--quality` to use the default profile.

```sh
ultraconvert-engine --estimate-video-size --to mp4 --video-codec hevc --video-size 720 --video-fps 24 --video-speed veryfast --video-audio mute -- "clip.mkv"
ultraconvert-engine --here --to mp4 --video-codec hevc --video-size 720 --video-fps 24 --video-speed veryfast --video-audio mute -- "clip.mkv"
```

Mixed-category batches use a JSON `--plan` file such as `{"image":"webp","audio":"opus","video":"mp4","document":"docx","geo":"gpkg","config":"yaml","pdf":"png"}`. Pass each path as a separate quoted argument. Use `--` before file paths that start with `-`. Conversion exit codes: 0 success, 1 per-file failure, 2 invalid invocation, 130 cancelled. Setup-check exit codes: 0 available, 1 needs attention.

