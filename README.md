# Quran Pen — قلم القرآن

An offline Android tablet Quran reader (604-page Madinah Mushaf, Hafs) for writing, highlighting and drawing over the pages with the Samsung S Pen. Annotations live in a separate vector layer; the Mushaf pages are never modified.

Primary target: Samsung Galaxy Tab S8+.

Mushaf pages: the official free digital copy of the Madinah Mushaf (Hafs) from the **King Fahd Glorious Qur'an Printing Complex**, rendered unmodified from the publisher's files. See [Quran page assets](#quran-page-assets).

---

## Status

| Area | State |
|---|---|
| Reader: swipe navigation, surah/juz index, go-to-page, bookmarks, last position, zoom/pan, double-tap zoom, fit page / fit width, full screen | Implemented, covered by widget tests |
| Annotation engine: pen (pressure), highlighter, partial and whole-stroke eraser, lasso move/resize/delete, undo/redo, clear page, show/hide, colours, sizes | Implemented, covered by unit and widget tests |
| S Pen: stylus vs finger separation, pressure, eraser end, side button as temporary eraser, hover cursor, palm rejection | Implemented with Flutter pointer APIs; **not yet tested on a physical Galaxy Tab S8+** |
| SQLite persistence (Drift), write-behind saving, restore after restart | Implemented, covered by tests (including a "write → close → reopen" widget test) |
| Arabic RTL UI, light and dark themes | Implemented |
| Authentic Mushaf page images | All 604 pages bundled (King Fahd Complex, Hafs); surah start pages spot-checked |
| Release APK | `app-arm64-v8a-release.apk` (123 MB, for the Tab S8+) and universal `app-release.apk` (160 MB), debug-key signed |

No feature has been verified on real S Pen hardware. Everything marked "implemented" has been verified by `flutter analyze` (no issues) and `flutter test` (83 tests passing) on the Flutter 3.44.1 / Dart 3.12.1 toolchain.

---

## Setup

Requirements: Flutter 3.44.x stable (Dart 3.12), Android SDK 36, JDK 17+.

```bash
flutter pub get
dart run build_runner build      # regenerates lib/core/database/app_database.g.dart
flutter analyze
flutter test
flutter build apk --release --split-per-abi   # per-CPU APKs (smaller)
flutter build apk --release                   # universal APK
```

Install on the tablet (USB debugging enabled). The Galaxy Tab S8+ is arm64:

```bash
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

### App icon and logo

The launcher icons and in-app logo are generated from the top-left tile of `assets/icons/Quran Pen Logo Collection.png`. The sheet itself is not bundled in the APK. To regenerate them after changing the sheet (requires Python with Pillow):

```bash
py tool/generate_icons.py
```

This writes `assets/icons/app_logo.png`, the legacy and adaptive launcher icons (including the Android 13 themed/monochrome icon) under `android/app/src/main/res/mipmap-*`, and a preview at `build/icon_preview.png`.

### Release signing

`android/app/build.gradle.kts` signs release builds with the debug key so the APK can be side-loaded for testing. Before distributing the app, create a keystore and configure `signingConfigs` as described in <https://docs.flutter.dev/deployment/android#sign-the-app>.

---

## Quran page assets

**Source.** The free digital Madinah Mushaf (Hafs) published by the King Fahd Glorious Qur'an Printing Complex at <https://dm.qurancomplex.gov.sa>: the download `1441-AI-hafs.zip` (604 PDF-compatible Adobe Illustrator files). The Complex permits free use of its digital Mushaf in websites and software. The app credits the Complex in Settings → About. Re-read the Complex's current terms before any public or commercial release.

**Bundled files.** `assets/mushaf/page_001.webp` … `page_604.webp`, 1700 × 2431 px, 102 MB in total.

They are produced by `tool/convert_mushaf.py`, which:

- reads the `.ai` files straight from the zip;
- rasterises each page exactly as published, with no cropping, recolouring or other edits;
- reduces each page to a 32-colour palette without dithering and stores it as **lossless** WebP, so diacritics keep exact edges with no compression softening;
- fails if any page is missing or differs in size.

To regenerate (requires PyMuPDF and Pillow):

```bash
py tool/convert_mushaf.py mushaf_source/1441-AI-hafs.zip
```

Keep the original zip **outside** `assets/mushaf/`. Every file in that folder is packed into the APK. `mushaf_source/` is git-ignored for this purpose.

**Page shape.** Every page is 382.68 × 547.09 pt, so `kPageAspectRatio = 382.68 / 547.09` (≈ 0.6995) in `lib/core/constants/quran_metadata.dart`. Annotations are stored relative to the page box, so this value must not change once pages have been annotated.

**Navigation metadata.** `quran_metadata.dart` holds only surah names and the start pages of surahs and juz'. It contains no Quranic text. Surah banners on pages 50, 77, 106, 128, 151, 177, 187, 208, 293, 440, 582 and 604 were checked against the bundled images and match.

Missing pages, if any are removed, fall back to a placeholder labelled *"PLACEHOLDER — not Quran content"*.

---

## Using the app

| Action | Input |
|---|---|
| Turn page | Finger swipe. RTL, like a printed Mushaf: swipe left-to-right for the next page. Or use the ‹ › buttons. On a zoomed page, pan to the edge and keep dragging to turn |
| Page-turn style | Settings → Page display: *Book* (default; the turning page slides over the page beneath, which stays still and dims) or *Slide* |
| Zoom / pan | Two-finger pinch; one finger pans while zoomed; double-tap toggles 2.5× zoom; ⛶ button fits the page |
| Write / highlight / erase / lasso | S Pen with the selected tool |
| Temporary eraser | S Pen eraser end (if present) or hold the S Pen side button |
| Toolbar | Tap a selected tool again to open its size panel; ● opens colours (pen, highlighter and marker each keep their own); the arrow hides the toolbar |
| Temporary marker (تحديد حر) | Like the self-erasing pen in Samsung Notes: freehand marks that stay for 5 s (adjustable 1–30 s), then fade out over 0.6 s. Its own colour and thickness, an even line (no pressure). Never saved, not in undo/redo, and never touches permanent ink |
| Select and move (تحديد ونقل) | Lasso: draw around ink to select it, then drag to move or a corner to resize; the toolbar shows a delete button while something is selected |
| Show/hide top bar | Single finger tap on the page |

Fingers never draw unless *Settings → Finger drawing* is enabled. With it enabled and a drawing tool selected, one finger draws and two fingers zoom; select ✋ (read only) to swipe pages again.

---

## Architecture

```
lib/
  core/
    constants/quran_metadata.dart   604 pages, surah/juz start pages (navigation only)
    database/app_database.dart      Drift schema: Annotations, Bookmarks
    theme/app_theme.dart            emerald / gold / warm-white, light + dark
    utilities/page_transform.dart   page-space ↔ pixel, ZoomState maths
  features/
    annotation/                     independent of the reader UI
      domain/      Stroke, StrokeCodec, AnnotationHistory (undo/redo), eraser, geometry/lasso
      data/        AnnotationRepository, AnnotationWriteBehind, per-page Riverpod notifier
      input/       PointerPolicy (stylus vs finger, palm rejection, pressure)
      painter/     stroke rendering, live overlay
      presentation/ AnnotationLayer (drawing input), AnnotationToolbar, tool state
    quran/         page assets, placeholder page, ZoomablePage, ReaderScreen, surah/juz index
    bookmarks/     bookmark providers and list
    settings/      AppSettings (SharedPreferences), settings screen
    home/          home screen
  main.dart
```

### Coordinate system

Every stroke point is stored as `(x, y, pressure)`, where `x` and `y` are fractions (0–1) of the page width and height. Stroke width is stored as a fraction of the page width. Zoom and pan are a matrix applied above the page box, and the `AnnotationLayer` lives inside that transform. Pointer positions therefore arrive in un-zoomed page-box pixels and are normalised immediately. Rotation, screen size, zoom and fit mode never touch stored data.

Hit-testing (eraser, lasso, resize) uses a "metric" space `(x, y·h/w)` so circles are round on screen.

### Gesture model

Finger navigation is handled with a raw `Listener` in `ZoomablePage`. The PageView has `NeverScrollableScrollPhysics` and is driven through `ScrollPosition.drag()`. This avoids two problems with recogniser-based paging:

- A PageView drag recogniser wins the gesture arena as soon as the first finger lands, then ignores the second finger, which breaks pinch-zoom. Tests caught this during development.
- The recogniser would also turn pages with the S Pen.

`PointerPolicy` decides who may draw (stylus, mouse, and optionally fingers) and who may navigate (fingers only, and only while the pen is inactive).

### Palm rejection (best effort)

- Android already cancels many palm contacts; these arrive as `PointerCancelEvent`, and any unfinished stroke is discarded.
- While the S Pen is down or hovering, and for 700 ms afterwards, finger contacts are ignored for navigation and drawing. Fingers already on the screen are dropped when the pen becomes active.
- Software cannot guarantee full palm rejection. This must be tuned on the device.

### Persistence

- One row per stroke: `Annotations(id, pageNumber, type, color, strokeWidth, seq, createdAt, updatedAt, pointsData BLOB)`, indexed by page. Points are packed as float32 triples, 12 bytes per point, with a version header.
- Only completed edits are saved: a finished stroke, an eraser drag, a lasso move. They go into `AnnotationWriteBehind`, which coalesces them per stroke id and writes one transaction after 300 ms. Nothing is written during pointer movement.
- The queue is also flushed on page change, when leaving the reader, and on app pause/hide/detach.
- Undo history is in memory per page for the session. Each undo or redo is itself persisted.
- Deviation from the original spec: there is no `QuranPage` table, because page metadata is static and lives in code. `AppSettings` uses SharedPreferences, as the stack section of the spec requested, rather than a table.

### Rendering

Each page has three layers, each in its own `RepaintBoundary`:

1. Page image.
2. Committed strokes (`CommittedStrokesPainter`).
3. Live overlay (`OverlayPainter`): the in-progress stroke, lasso, selection and eraser ring.

Pointer moves update a `ChangeNotifier` and repaint only the overlay. No widgets are rebuilt during a stroke. Pressure-sensitive pen strokes are drawn as width-varying quadratic segments through midpoints; highlighters are drawn as a single translucent path, so self-overlaps don't darken.

---

## Daily reading goals and progress

Open it from the **وِرد اليوم** card on the home screen. Settings → الوِرد اليومي sets the goal and the counting threshold.

- **Goal:** 1, 2, 5, 10 or 20 pages a day, or any custom number of pages; or Juz' per day, counted as 20 pages per Juz' of the Madinah Mushaf. Changing the goal updates today's record only; past days keep the goal that applied then.
- **Dashboard:** today's progress ring (read, goal, remaining, %), a quiet message when the goal is reached, current and longest streak, total pages, active days, total reading time, and the month calendar.
- **Reports:**
  - Today: pages, goal, % and duration.
  - Week: total, daily average, days the goal was met, best day, and a 7-day chart.
  - Month: total, daily average, goals met, active days, longest streak, a daily chart and the calendar.
- **History:** month by month, each day showing pages, goal, % and duration. Tap a day to see which pages were read, with their surahs and times.

Every figure is computed from the stored records; there is no sample data.

### How a page counts as read

`ReadingTracker` (`lib/features/reading_progress/domain/reading_tracker.dart`):

1. The reader reports which page is visible: on open, on every page change and on close.
2. A page counts once it has been visible for **20 s of active time** (configurable: 10, 20, 30 or 60 s). Active means the reader is open, the app is in the foreground, and no other screen (such as Settings) covers it.
3. Time in the background, with the screen off, or while Settings is open does not count. If you leave and come back to the same page, the time already spent still counts.
4. Pages flicked past faster than the threshold never count.
5. Each page counts **at most once per local calendar day**, enforced by a `(day, page)` primary key. The same page on another day counts again.
6. Reading time is the active time on screen, capped at 5 minutes per page visit so a tablet left open does not log hours. Time that runs past midnight is split between the two days.
7. A day counts as active, and continues the streak, if at least one page was read.

Battery and storage: there is no polling. While the visible page hasn't counted yet there is one one-shot timer; after that, none. The database is written when a page counts and when an active stretch ends (page change, pause or close). A counted page is saved immediately, so a crash can lose at most the reading time of the current stretch.

Dates and timezones: days are stored as local `yyyy-MM-dd` dates at the moment of reading, so a later timezone change never moves them. Streaks use calendar-day arithmetic, which daylight saving can't affect. If a timezone change makes the newest record look like it's "after" today, the streak continues from that record instead of resetting.

### Storage

All data lives in the same local SQLite database as the annotations. The schema goes from v1 to v2 with an upgrade step, so existing annotations and bookmarks are kept.

| Table | Contents |
|---|---|
| `reading_days` | One row per day with reading: `day`, `pages_read`, `goal_pages` (the goal that day), `reading_seconds` |
| `page_reads` | `(day, page_number)` primary key, `read_at` |

Goal settings are in SharedPreferences. Reading progress and goals are not synced between devices.

### Page sync

With a signed-in account, the last read page follows the reader across devices (`lib/features/sync/`). It is stored in Firestore as `progress/{uid}` = `{page, readAt}`; the newest position wins, not the highest page. A page turn is sent after 3 seconds on the page, or when the app is left. An open reader is never turned by itself: it offers to go to the synced page. The rules must be deployed once: `firebase deploy --only firestore:rules`.

### Notifications

All off until the reader turns them on (Settings → Notifications, or the bell on the Friends screen). Code is in `lib/features/notifications/`.

- **Reminders, on the phone only:** a daily reminder at a chosen time (skipped once the day's goal is met) and a warning at 20:00 before a streak breaks. Up to 14 days are scheduled ahead and renewed whenever the app is used. They use inexact alarms, so they can be a few minutes late and need no exact-alarm permission.
- **Friend pushes:** a friend met today's goal (at most once per friend per day, combined into one message), or sent a nudge or cheer. Each device stores its choices and quiet hours in `push/{uid}/devices/{token}`. A push that falls in quiet hours is dropped; a nudge still shows in the app.

The sender is `push-server/worker.js`, a Cloudflare Worker, so the Firebase project can stay on the free plan. The app calls it after publishing a met goal or storing a nudge; it checks Firestore before sending. It tells at most 20 friends per event. Test with `node --test` in `push-server/`.

To turn friend pushes on:

1. Google Cloud console → IAM → Service accounts (project `quran-pen-70486`): create one with only the roles *Cloud Datastore User* and *Firebase Cloud Messaging API Admin*, and download a JSON key. Keep the file out of this folder and delete it after step 3.
2. Cloudflare dashboard → Workers & Pages → create a Worker, then paste `push-server/worker.js` into its editor and deploy.
3. In the Worker's settings add a **secret** named `FIREBASE_SERVICE_ACCOUNT` with the whole JSON as its value.
4. Put the Worker's address in `kPushServerUrl` (`lib/features/notifications/data/notification_prefs.dart`) and build the app.
## Automated tests (`flutter test`)

| File | Covers |
|---|---|
| `test/annotation_domain_test.dart` | Coordinate transforms, rotation invariance, zoom maths (focal point, clamping, zoomed-input mapping), stroke serialisation and deserialisation (including corrupt data), undo/redo (including move and clear), history bound, eraser (whole, split, trim, sparse segments, aspect-correct radius, undo), lasso selection and transform |
| `test/reading_progress_test.dart` | Reading tracker with a fake clock: dwell threshold, rapid swipes, duplicate visits, next-day re-reads, background and covered time, interrupted sessions, per-visit time cap, goal partial/complete, midnight split, timezone jumps; streaks; weekly and monthly reports; SQLite idempotency, restart, goal snapshots, and the v1→v2 database upgrade |
| `test/pointer_policy_test.dart` | Stylus vs touch, palm grace period, hover suppression, finger-drawing option, pressure normalisation |
| `test/position_sync_test.dart` | Page sync between two simulated devices: newest wins, debounce and leaving the app, pages saved before sync existed, a slow clock, account deletion |
| `test/persistence_test.dart` | Drift round-trip, write-behind coalescing, restart with a new provider container, bookmarks |
| `test/reader_widget_test.dart` | Real pointer events through the reader: stylus writes without turning the page; finger swipe turns the page (RTL); palm swipe ignored while the pen is down; pinch-zoom then write lands at the correct page position; write → close → reopen restores ink; rotation; lasso move, undo and delete; toolbar undo/redo and eraser-end erasing; page turning (finger tracked from the first pixel, book vs slide transition, edge-swipe on a zoomed page, no turn on a wobbly vertical pan, last page saved after settling) |

The tests run on the host. Hardware stylus behaviour (real pressure curves, hover range, side button codes, OS palm cancellation) can only be verified on the device. See the checklist below.

---

## Manual test checklist: Samsung Galaxy Tab S8+

Record pass/fail and notes. None of these have been run yet.

1. ☐ Open a page and write with the S Pen. Ink follows the pen tip with no visible offset or lag.
2. ☐ Navigate to another page with a finger swipe, then come back. Ink is still in the same place.
3. ☐ Pinch-zoom to about 3× and write a word over a specific word. Zoom out: the ink stays aligned with that word.
4. ☐ Rotate the device in both directions. Ink stays aligned with the page content.
5. ☐ Force-stop the app (Settings → Apps → Force stop), reopen it, return to the page. All ink is present and aligned.
6. ☐ Reboot the tablet and repeat step 5.
7. ☐ Rest your palm on the screen while writing. No page turn, no zoom, no stray marks.
8. ☐ Holding the S Pen, swipe with a finger: the page turns. Pinch with two fingers: the page zooms. Neither draws.
9. ☐ Pressure: light and heavy strokes produce visibly different widths, and the toggle in Settings disables this.
10. ☐ Hold the S Pen side button and drag: it erases, then returns to the previous tool on release. Record which button code the S Pen reports if this doesn't work.
11. ☐ Hover with the eraser or highlighter selected: a ring cursor follows the pen.
12. ☐ Highlighter over a line of text: the text stays readable through it and overlaps don't darken.
13. ☐ Partial eraser splits a stroke; whole-stroke mode removes it; undo restores both.
14. ☐ Lasso: select, move, resize from a corner, delete. Undo reverses each step.
15. ☐ Write long strokes quickly for a few minutes. No jank, and memory stays stable (check in Android Studio Profiler).
16. ☐ Flip quickly through about 50 pages. No memory growth, and the pages render (with real assets).
17. ☐ Toggle dark mode, full screen, hide toolbar and fit width; the reader stays usable in each.

---

## Known limitations and remaining work

- **The toolbars overlay the page.** While visible, the top bar covers the page header (surah and juz names) and the toolbar covers the bottom edge. A single tap hides the top bar, and the toolbar can be hidden.
- **Pages are not darkened in dark mode.** They are shown exactly as published.
- **Not tested on physical S Pen hardware.** The side-button mapping (`kPrimaryStylusButton`), pressure range and hover behaviour come from Flutter's documented pointer API and need on-device confirmation. Native Kotlin `MotionEvent` integration was not needed for the current feature set. If on-device testing shows missing data, such as Samsung-specific button codes, add a small platform channel at that point.
- **Strokes are not raster-cached.** Committed strokes repaint as vectors whenever the page's stroke list changes. This is fine for typical pages, but a page with thousands of strokes may need cached `Picture`s per stroke.
- **Rendering latency** depends on Flutter's frame pipeline. Android's front-buffered/low-latency ink APIs are not used.
- **Undo history is per session**, and is lost when the app is restarted. The annotations themselves are not lost.
- No export, backup or sync of annotations yet. The data is a single SQLite file, `quran_pen.sqlite`, in app storage.
- Phone layouts are functional but not optimised; tablets were the priority.
- No bundled Arabic UI font. The system Arabic font is used to avoid font licensing questions.

## External dependencies

| Package | Use | Licence |
|---|---|---|
| flutter_riverpod 3.x | State management | MIT |
| drift / drift_flutter, drift_dev, build_runner | SQLite persistence and code generation | MIT / BSD-3 |
| shared_preferences | Settings | BSD-3 |
| intl, flutter_localizations | Arabic localisation of Material widgets | BSD-3 |

No Quran text, page images or fonts from third parties are included.
