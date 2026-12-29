# Changelog

## 2.3.0 · Unreleased

- Export PDF pages and selectable text, create PDFs from images or UTF-8 text and convert plain text to and from document formats. Add Poppler to setup checks.
- Choose a video codec, resolution limit, frame-rate ceiling, encoding speed and audio for MP4, MOV, M4V and MKV. Keep video choices on retry. Estimate a single image or video at the default quality.
- Show longer manual jobs in a Live Activity where available or the menu bar. The display omits filenames and can be disabled.
- Click the empty queue to add files, use Return to open successful results, and switch panes with motion that respects Reduce Motion.
- Preserve video options through the in-app update handoff. Older rules need an explicit condition before they can process PDFs or TXT files.
- Batch queue updates, guard video edits against incoming Finder requests and protect image output paths containing percent sequences.

## 2.2.0 — 2026-12-29

- Measure one image at a chosen quality before converting. Improve short-track audio estimates and video sampling. Cancel a measurement without creating a destination file.
- Keep compatible Finder choices in mixed batches and ask for any missing formats. Retain the format review across queue changes and deferred update relaunches.
- Search reports with ⌘F and jump to the next issue. Reveal results across up to eight folders and explain missing items. Confirm cancellation while converting.
- Check the reviewed source and known geospatial companions again before publishing. Keep successful results available when another row changes. Preserve decomposed accents in output names.
- Reduce repeated work on large batches and watched folders. Verify output sets and archives before moving originals. Improve cancellation and replacement handling.
- Update the English and French guides with native screenshots and add a local end-to-end test for the Mac app and conversion engine.

## 2.1.0 — 2026-12-29

- Align the four Getting Started topics with the converter, Finder, Folder Rules and Settings. Add keyboard navigation including French number-row shortcuts.
- Add Review formats for mixed batches, Undo Clear with fresh inspection, Space for detailed errors and ⌘B for Batch options. Keep ⌘Return on the displayed destination. Ask before cancelling a conversion on close or quit.
- Disclose local paths in destination reports and preserve custom destinations after relaunch. Reject oversized Finder requests without replacing an existing queue.
- Require fresh consent when changing how a rule handles originals. Keep unsaved edits visible, focus new blocks and explain the effects of processing existing files.
- Improve French instructions, setup checks, warnings and result dates. Preserve original diagnostics for copying and keep stored reports unchanged.
- Refresh the [English](README.md) and [French](docs/FR.md) guides with native app screenshots and sample files.

## 2.0.0 — 2026-12-29

- Added English and French app resources, localized Finder Services and a [French guide](docs/FR.md). Folder rules, format identifiers and preferences work across language changes.
- Let longer labels expand in Settings and the destination selector. Improved keyboard and accessibility descriptions and corrected right-to-left disclosure arrows.
- Reuse audio duration and source size totals while adjusting quality. Reject invalid metadata and keep cancellation feedback visible as results arrive.
- Keep complete UTF-8 result messages after a large batch. Reject duplicate plist keys and correctly recognize JSON schemas with list-valued types.
- Publish groups of companion files using an exclusive rename. Protect existing files when handling a failed copy on external storage.

## 1.9.3 — 2026-12-22

- Added **Save a conversion report** in Batch options. Reports are on by default. Turning them off keeps per-file results in the queue.
- Omit raw tool commands from new reports, separate results by source folder for Convert Here and preserve completed outputs when report storage fails.
- Limit the environment passed to conversion tools, folder rule jobs and setup checks. Resolve tools from known installation locations.

- Keep queue labels, button counts and estimates in sync when skipping matching files. Avoid restarting fades on repeated clicks and respect Reduce Motion.
- Fix a macOS hang during mixed GeoPackage and media inspection. Reduce repeated file checks and sample probes.
- Fix GIF → WebM, MP3 → WavPack, raw MPEG recognition, KML/KMZ → GPX and short AAC duration estimates. Preserve GPX waypoint and route heights and respect embedded WKT coordinate systems.
- Handle 5.1 Opus audio, disclose stereo mixes and block invalid audio extraction after GIF steps. Reject a lost audio track or a severely shortened video before publication.
- Keep underscore-prefixed outputs and check for source changes during conversion. Add opt-in [format matrices and public sample checks](docs/audits/2026-12-22-formats.md).

- Exclude matching files from quality estimates when **Skip files already in target format** is enabled, and explain when custom quality will be skipped.
- Compare estimated output size with the original size, including when a conversion may make the file larger. Audio batch estimates identify their total and exclude skipped inputs.
- Show **Estimate Again…** when a sampled estimate needs refreshing, report the current sample scene, and bring the result and its button into view without a layout animation.
- Reject invalid estimate durations, missing quality and changed source files before encoding; clean up temporary samples after cancellation or failure.

## 1.9.2 — 2026-11-11

- Match the current Homebrew GDAL bindings with Python 3.15. Build and verify a replacement runtime before swapping a manual installation.

- Show live encoding progress for a single audio or video file when its duration is known. The progress bar animates while waiting for a measurable update.
- Estimate the size of one video at the selected custom quality by encoding short temporary samples. Changing the slider requires a fresh estimate.
- Regression coverage for MPEG transport streams named as MKV, sampled estimates, and live progress.

## 1.9.0 — 2026-10-15

- Optional **Start minimized at login**, with a recoverable menu bar icon even without rules. File opens, Finder presets and update restoration return to the foreground; the option defaults off.
- Native General, Updates and Finder Settings panes with remembered selection, consistent trailing action columns, readable status messages and explicit disabled-option guidance.
- Independent Custom quality controls for lossy image/audio/video outputs. Audio shows target bitrate and an approximate duration-based size; image/video estimates explain their limits. Existing encoder defaults remain when Custom quality is off.
- Fix Custom quality toggle jitter: settle stack layout once, reveal only what is needed and fade the controls, with rapid-toggle and Reduce Motion regressions.
- Native read-only Conversion Report window with complete errors/notes, Copy and Reveal actions; Activity Details provides full recovery text.
- Keep the save location visible in the conversion bar, with a shortcut to its controls; label the optional geospatial CRS explicitly.
- More readable rule/Activity helpers, standard Hide/Window menus, compatible queue context targets and a larger Finder format picker. Hidden stale CRS values cannot affect later conversions.
- Runtime-first Homebrew upgrade coverage against the real previous cask, including preferences, rule and Finder-action preservation. Normal removal retains owned Finder actions; optional zap removes only those actions.
- Extended native, startup, quality-encoding, report security, compact-layout and Homebrew regression checks.

## 1.8.3 — 2026-10-14

- Homebrew runtime installation uses verified cached wheel downloads without a redundant fetch inside its build sandbox. The app cask checks published GitHub releases for its latest version.
- Release automation verifies published artifacts, updates the custom tap, waits for its installation tests and publishes the signed appcast last. Safe resumption retains the original release/tag provenance; a missed tap CI event can be dispatched explicitly.
- Real production updates 1.8.0 → 1.8.2 → 1.8.3 downloaded, installed and relaunched on the maintainer's Mac, preserving queued selections, all 11 persistent preferences and saved-rule bytes. Post-update conversion, native setup and Homebrew adoption passed.
- Illustrated update instructions and public verification records. Universal Developer ID signed, Apple-notarized app; Intel physical hardware remains untested.

## 1.8.2 — 2026-10-14

- Custom Homebrew tap with a GUI app cask and managed conversion-runtime formula, pinned downloads and source/wheel checksums. Existing manual installations retain their working runtime.
- Settings provides Open Download Page for manual installation or repair. Read-only version and setup commands support installation checks.
- Automatic version-tag release pipeline with native/security tests, Developer ID signing, Apple notarization, all release assets, public download verification and Homebrew CI. Signing credentials remain on the maintainer's Mac.

## 1.8.0 — 2026-10-12

- Signed Sparkle updates from GitHub with Check for Updates, download/install/relaunch, daily checks and optional background download/install on quit.
- Queue, format and destination restoration after relaunch; updates wait for conversion/preview work and unsaved rule edits. Settings and saved folder rules are retained.
- Modified feed/archive rejection and interrupted-update recovery tests, plus an isolated actual-app update test. Universal signed/notarized public release.

## 1.7.0 preview — 2026-10-12

- Cohesive 180 ms native transitions for rule navigation, Builder/Activity, guidance, window presentation and batch options. Rapid clicks cancel obsolete scroll transitions; Reduce Motion switches to immediate updates. No idle animation timer.
- Precisely matched puzzle seams, consistent 20 pt side padding, aligned condition/action controls, larger essential text and adaptive selected-rule contrast. Settings icons stay beside their titles at every checked window size.
- Return to the Builder when adding an action or switching rules from Activity, and reset guide scrolling when changing topics.
- Colourful native puzzle rule editor with fitted action blocks, drag snapping, keyboard reorder, persistent action palette and stage navigation.
- Explicit match/no-match paths, labelled live filename illustrations, compact read-only preview summaries and full selectable plans.
- Preserve custom settling times, unknown draft values and filename text across operator changes. Structural edits retain scroll position; stale controls and drag sessions cannot change replacement blocks.
- Fix stale table-row crashes, incorrect existing-file queue feedback during scans, incompatible default actions and impossible conversion chains. Bound disabled drafts as well as enabled rules.
- Align preview eligibility with watched subfolders and skipped hidden/package/linked paths. ALAC automation publishes `.m4a`, matching its container and the live example.
- Expanded native editing, persistence, source-safety and minimum-layout regressions; event-driven watching and separate conversion engines retain their resource limits.
- Bound Run Existing Files against the current waiting queue, skip queued/running sources, preserve settling waits and prioritise unhandled files. Queue-full warnings remain visible; paused saves correctly describe watcher state.
- Retain the single-watcher lock until cancelled work has completed cleanup.
- Reuse the owned app in either Applications location during updates and removal, preventing an accidental second install or stranded global app. Refuse unowned, linked or ambiguous destinations.
- Universal native app packaging for Apple Silicon and Intel, with sealed architecture provenance and matching release metadata. Intel compilation is verified; Intel hardware and engine operation remain untested.
- Clearer offline guide, exact Service names, ordered rename examples, selected-only queue review wording and accessible Settings button labels. Content-size minimums now match native layout checks.
- Shorter illustrated README with a separate detailed usage guide.
- Developer ID signed universal app accepted by Apple, with stapled notarization and Gatekeeper checks verified; conversion engines remain separately installed.

## 1.6.0 preview — 2026-10-09

- First-use Getting Started window with task guides and direct routes for manual conversion, Finder, folder rules and startup. Visible Settings and numbered conversion steps.
- Plain-language advice for all 62 output formats; clearer Quick Actions vs Services and login-off state.
- Mixed-selection shortcuts require compatible targets for every file. Finder presets that cannot apply to the whole selection block conversion until explicit per-category review.
- Persistent rule setup checklist, ALL/ANY/wait explanations, unsaved-state text and reachable read-only preview details with full output/archive paths. Run Existing Files respects saved-rule prerequisites.
- Discard resets hidden original-removal acknowledgement; source and cancellation protections remain covered.
- Developer ID signed, Apple-notarized native app with a stapled ticket and verified Gatekeeper acceptance. Xcode's existing account authorizes upload/export; source provenance and strict certificate/ticket gates protect reuse. Engines remain a separate public installation; the complete bundled development app retains its distribution gates.
- Canonical ICNS artwork for Finder document icons avoids a reproduced nonfatal macOS 27 IconServices fault during registration; Quick Action artwork stays in place.
- Automatic Finder setup recognises only the system/user Applications roots, including subfolders; launching Xcode archive candidates cannot repoint installed workflows.

## 1.5.1 preview — 2026-10-07

- Rule navigation/closing offers Save Changes, Keep Editing and Discard Changes. Discard actually restores the saved rule; failed saves block navigation.
- Cancellable, serialized read-only file tests. Edits, rule switches, window closing and quit invalidate late results; quit waits for test cleanup.
- Test previews refuse linked or changed sources and apply the same document/GIS source-action protections as conversion.
- Native Undo/Redo/Cut and Close Window commands; an explicit Cancel/Escape action in the Finder format chooser.
- Explicit app-delegate retention across the event loop so optimized builds keep their controllers/actions alive.
- Cached Activity date formatting and complete empty-row reset when table cells are reused.
- The neutral native glass design and existing format support remain in place. Public packaging retains the separate-runtime installer and is not notarized.

## 1.5.0 preview — 2026-10-07

- Native folder automation with a neutral native glass block rule builder, templates, ALL/ANY content/name conditions, ordered conversion and rename steps, output routing, and explicit after-success Keep/Archive/Trash policies.
- Event-driven watching, stable-file waiting, first-match priority, one automation job at a time, manual-batch priority, menu-bar pause/resume and persistent local activity. Existing files are ignored on startup; Run Existing Files is an explicit action.
- Safety limits, exclusive output publication, loop prevention, source-change/cancellation checks, linked-file exclusion and a cross-process watcher lock. Document/GIS originals must be kept because of companion resources.
- Finder “Convert Here with UltraConvert — Choose Format…” service with a grouped picker for all 62 formats; category/format submenus in the app's file-row menu. Finder Services/Quick Actions remain flat under macOS control.
- Optional start-in-menu-bar setting alongside Launch at Login and automatic Finder registration. Default startup preferences stay off unless enabled by the user.
- Size-optimised Swift compilation; no conversion subprocess or polling timer while folder watching is idle.
- Public preview retains the separate engine installer and is not notarized. The local standalone development app retains all engines and format support.

## 1.4.0 preview — 2026-10-06

- Native Settings (⌘,): optional Launch at Login with macOS approval/error status, automatic Finder registration preference, manual Quick Action repair, Services refresh and system settings shortcuts. Repair templates are included in every native app.
- Public preview includes the native app with the established runtime installer; engines are downloaded separately. It is ad-hoc signed and unnotarized.
- Self-contained local-development app builder: private Python/packages, all conversion engines, dependent libraries, decoder modules and GIS data live inside the app.
- Native runtime selection with isolated Python startup; bundled tools never silently fall back to Homebrew or PATH.
- Native first-launch Finder Quick Action installation uses the actual app location, preserves owned earlier actions and refuses unrelated installations.
- Smaller development bundles preserve all exported symbols, geographic precision grids and Calibre plugins while removing debug/local symbols and Python development headers.
- Drag-to-Applications development DMG tooling, dependency provenance and standalone conversion verification.
- Public standalone binary distribution remains gated on corresponding-source/licence completion, Developer ID signing, notarization and quarantined clean-Mac checks. The current local engine bundle requires Apple Silicon/macOS 27.

## 1.3.0 — 2026-10-06

- Six native Finder Services presets: PNG, JPEG, WebP, MP3, Opus and MP4. Shortcuts choose a compatible format and open a reviewable batch; a running batch is never interrupted.
- File-row context actions for original/result reveal, file-name/error copying and removal; Retry Failed reloads failed files for recognition and review.
- Source → target previews, concise actionable error labels, separate status/action rows and compact-window checks for completed batches.
- Skipped-only batches no longer offer empty results or claim files were saved. Cancelled recognition has a specific message, and pending incoming file selections merge without losing earlier selections.
- Cached queue rows and coalesced updates replace repeated whole-queue rebuilding/redrawing. A five-sample synthetic benchmark reduced recognition-row preparation from 1.62s to 0.12s for 1,000 rows; this does not measure engine speed or real-user latency.
- Expanded native regression checks and documented a 9.0/10 developer UX assessment with remaining validation limits.

## 1.2.1 — 2026-10-06

- Convert Here places ordinary outputs directly beside their originals, with no batch or per-file folder. Existing names get numbered suffixes; originals and existing outputs are retained.
- Formats with linked media or multiple companion files use one adjacent folder, preserving relative references and GIS sidecars.
- Convert Here reports live separately in Application Support; Report still reveals them, and Show Results selects the actual converted files.
- Added real OPUS→MP3, repeat/concurrent/case-insensitive collision, symlink, unsupported-hard-link, cancellation, GPKG and document/sidecar placement regressions.

## 1.2.0 — 2026-10-06

- Modern native layout with rounded content cards, clearer typography, system colours and a fixed conversion bar. Liquid Glass on macOS 26+, with a native material fallback on older systems.
- File queue with Finder icons, detected types and per-file conversion results; drag and drop, Add Files, Remove Selected, Delete and Clear. Repeated paths are ignored when appending.
- Independently scrolling queue and grouped format selectors keep mixed batches compact. Chosen formats survive queue edits.
- Clearer destination choices, collapsible Batch options, file counts on Convert and distinct busy/completed/attention states.
- Updated offline Quick Start and README for the new controls. Public builds remain ad-hoc signed and unnotarized.

## 1.1.0 — 2026-10-06

- Matching logo icons in both Finder Quick Actions and macOS 27's Finder Settings list, with resource forks preserved during installation.
- Offline Quick Start, Finder Settings shortcut, local setup diagnostics and optional setup-report copying.
- Show Report, open the default destination, copy result counts, clearer destination paths and remembered file-picker folders.
- Category/control symbols and scrolling for mixed batches on smaller screens.
- Clear stale batch state after a new selection or conversion; friendly installer errors and numbered next steps.
- Expanded README with installation walkthroughs, first-batch examples, destination choices, permissions and troubleshooting.
- Hardened Runtime builds and optional Developer ID/notarization/stapling/Gatekeeper/DMG release pipeline. Published 1.1.0 remains ad-hoc signed and unnotarized pending distribution credentials.

## 1.0.0 — 2026-10-06

- Native AppKit app with a minimal U-arrow icon, six category format selectors and content-aware recognition.
- Two Finder actions: Convert Here and Convert to Destination, each supporting single files and mixed batches.
- Saved default destination, saved output formats, one to four jobs, skip-matching and open-results options.
- Fresh output folders, original preservation, result reports, failure isolation and reliable cancellation.
- 62 representative format round trips, geospatial sidecars/layers, document image resources and genuine Kindle/APE/ALAC routing.
- Archive/parser/resource safeguards, restricted engine policies, installer ownership checks, rollback and recoverable uninstall.
- Public source research, verification evidence, contribution/security guidance and pinned-action CI.
