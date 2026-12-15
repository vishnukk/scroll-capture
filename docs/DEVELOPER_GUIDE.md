# Scroll Capture developer guide

Scroll Capture is a native macOS menu bar utility. It samples a rectangular region on one display while the user scrolls, estimates how far the visible content moved between frames, and stitches the new rows into one PNG. The target app can be a browser, editor, document viewer, or any other app whose content macOS allows ScreenCaptureKit to capture. Processing and export happen locally.

## Requirements

| Requirement | Details |
| --- | --- |
| Runtime | macOS 14 Sonoma or later in a logged-in graphical session. |
| Build toolchain | Xcode Command Line Tools or Xcode with Swift 5.9 or later and a macOS 14 or later SDK. |
| macOS permission | Screen Recording, listed as **Screen & System Audio Recording** in System Settings. The app captures screen pixels and uses the user's manual scroll input. |
| Dependencies | Swift Package Manager and Apple frameworks. The package has zero external dependencies and needs no API keys or service configuration. |
| Disk and memory | A writable project directory for build output and a writable destination for PNG files. The app holds the active image in memory and allocates additional memory when encoding it. |

Use the following commands to check your environment. Run `xcode-select --install` if you need the Command Line Tools.

```sh
sw_vers
xcode-select -p
swift --version
xcrun --show-sdk-version
```

## Build, install, and update

Run the commands from the project directory containing [Package.swift](../Package.swift). On the original development machine the source folder is `~/scroll-capture`. A copy of the project can live in another writable location.

| Command | Result |
| --- | --- |
| `./script/build_and_run.sh` | Builds the release executable, creates `dist/Scroll Capture.app`, and opens it. |
| `./script/build_and_run.sh --build-only` | Builds and signs the bundle without launching it. |
| `./script/build_and_run.sh --verify` | Builds and opens the app, then checks that a `ScrollCapture` process exists. Quit other copies first so the process check pertains to the copy you intend to run. |
| `swift run StitchChecks` | Runs the synthetic frame and PNG checks without recording the screen. |
| `swift run -c release StitchChecks` | Runs the same checks using release optimization. |

[The build script](../script/build_and_run.sh) uses the release configuration and places SwiftPM caches under `.build/`. Its `--disable-sandbox` flag applies to the SwiftPM build invocation. macOS enforces Screen Recording permission separately at runtime. The script packages the executable in `Contents/MacOS/ScrollCapture`, installs [Info.plist](../Info.plist) into `Contents`, ad hoc signs the bundle, and verifies its signature. The output is a local development build. For general distribution, plan for Developer ID signing and notarization.

### First installation

Choose an install location such as your home folder or Applications. For a first install directly into your home folder, run:

```sh
SCROLL_CAPTURE_APP_PATH="$HOME/Scroll Capture.app" ./script/build_and_run.sh
```

You can also build with `--build-only` and copy the resulting `dist/Scroll Capture.app` to your preferred location using Finder. Open the **installed** copy from then on. The app's menu appears under its viewfinder icon in the macOS menu bar. The app uses `LSUIElement` and accessory activation, so you operate it from the menu bar.

On first capture, choose **Select Region…** and allow **Scroll Capture** in **System Settings → Privacy & Security → Screen & System Audio Recording**. Open the installed app again if macOS asks you to quit and reopen. Check this permission again if you reinstall or change where you launch the app from and macOS prompts you.

### Clean rebuild and reinstall

1. If you have a capture in progress, save it first. Choose **Quit Scroll Capture** from the menu.
2. For a from-scratch compilation, move the generated `.build/` directory aside if it exists, or build from a fresh copy of the project source. Use a fresh output location or move the previous generated `dist/Scroll Capture.app` aside before building.
3. Run `./script/build_and_run.sh --build-only`.
4. In Finder, replace the previously installed app bundle with the freshly built `dist/Scroll Capture.app`. Keep screenshots and the source directory in their existing locations.
5. Open the installed copy. Confirm that the menu bar icon appears, then perform the manual capture check below.

To verify the bundle installed in your home folder:

```sh
codesign --verify --strict "$HOME/Scroll Capture.app"
plutil -lint "$HOME/Scroll Capture.app/Contents/Info.plist"
open "$HOME/Scroll Capture.app"
```

## Capture a scrolling screenshot

1. Switch to the target app and bring the beginning of the content into view.
2. In the Scroll Capture menu, click **Select Region…**. Drag a rectangle around the vertically scrolling content. Keep the rectangle on one display. Press **Esc** or right-click to cancel selection. A selection smaller than 48 × 80 points stays in selection mode so you can redraw it.
3. Once the **record circle** appears, scroll with the mouse or trackpad inside the selected area. The blue outline marks the region and lets input reach the app underneath. Keep the window still. Move gradually enough that adjacent frames share recognizable content.
4. Scroll down or up as needed. If the menu reports **Scroll back toward the last captured area**, return gradually to a part that overlaps the last successful frame, then continue. If it reports **Image size limit reached**, finish and save the current image.
5. Choose **Finish and Save…** and a destination for the PNG. The outline disappears as the capture ends. Closing the save dialog keeps the image available in **Save Screenshot…**. **Discard Screenshot** releases that pending image. **Cancel Capture** ends an active session and discards its result.

Start a new capture if you need a different rectangle or another display. The saved PNG has the selected region's captured pixel width. Its height grows as additional content is discovered. Horizontal scrolling, automatic scrolling, cross-display rectangles, and automatic traversal of off-screen app content are outside the current workflow.

## Architecture

### Project layout

| Path | Responsibility |
| --- | --- |
| [Package.swift](../Package.swift) | Declares macOS 14, the app executable target, the stitching library target, and the offline checks executable. |
| [Info.plist](../Info.plist) | Sets bundle identity `local.scrollcapture.macos`, the executable name, supported system version, and menu bar app behavior. |
| [App.swift](../Sources/ScrollCapture/App.swift) | Owns the AppKit lifecycle, menu, capture session, status and error UI, and save dialog. |
| [RegionPicker.swift](../Sources/ScrollCapture/RegionPicker.swift) | Selects a rectangular screen region and translates between capture and window coordinates. |
| [RegionOutline.swift](../Sources/ScrollCapture/RegionOutline.swift) | Draws the blue, mouse-transparent outline while capture is active. |
| [DisplayCapture.swift](../Sources/ScrollCapture/DisplayCapture.swift) | Configures ScreenCaptureKit, receives frames, feeds the stitcher, and handles stream shutdown. |
| [Stitcher.swift](../Sources/ScrollStitch/Stitcher.swift) | Matches frames, maintains image row bands, and exposes the assembled `CaptureImage`. |
| [PNGWriter.swift](../Sources/ScrollStitch/PNGWriter.swift) | Converts the stitched BGRA buffer into an sRGB PNG and writes it atomically. |
| [StitchChecks.swift](../Checks/StitchChecks.swift) | Runs deterministic checks against frame alignment, image assembly, and PNG output. |

```mermaid
flowchart LR
    User["Drag a region and scroll"]
    Picker["RegionPicker"]
    App["ScrollCaptureApp"]
    Outline["RegionOutline"]
    Display["ScreenCaptureKit display stream"]
    Queue["DisplayCapture frame queue"]
    Stitch["Stitcher"]
    Save["Save dialog and PNGWriter"]
    PNG["Local PNG"]

    User --> Picker --> App
    App --> Outline
    App --> Display --> Queue --> Stitch
    Stitch -->|CaptureImage on finish| App
    App --> Save --> PNG
```

### App lifecycle and state

`ScrollCaptureApp` is an `@MainActor` AppKit application delegate. Its menu is generated from its current phase. The ordinary path is **Idle → Selecting → Starting → Scrolling → Finishing → Ready → Saving → Idle**. Cancelling selection returns to Idle. Cancelling capture stops the stream and returns to Idle. Cancelling a save or encountering a file-write failure returns to Ready, keeping the result in memory so the user can choose another location.

Each capture receives a unique session ID. The coordinator checks that ID before acting on asynchronous status, startup, or failure callbacks. On finish or cancel, it invalidates the ID and removes the outline. If ScreenCaptureKit stops unexpectedly after useful frames have arrived, the app can offer the partial image and reports the error. If a requested save has no complete frame, the user sees a no-screenshot message.

### Region selection and outline

The picker creates one transparent selection panel per connected display. The selection view tracks the drag in top-left, display-local point coordinates and clips it to that display. `CaptureRegion` stores the display ID, the local rectangle, the backing scale, and the display's frame. ScreenCaptureKit uses the local rectangle for cropping. The outline uses a screen rectangle converted to AppKit's global, bottom-left coordinate system, accounting for the display's origin and height.

The outline uses a separate, nonactivating AppKit panel. It ignores mouse events, stays visible when the target app is active, and draws its strokes just outside the selected rectangle. The ScreenCaptureKit filter also excludes Scroll Capture's own windows. These measures keep the outline out of the captured content.

### Frame capture and threading

`DisplayCapture` resolves the chosen display through `SCShareableContent`, builds an `SCContentFilter`, and sets the chosen rectangle as `SCStreamConfiguration.sourceRect`. The stream output size is the region's point dimensions multiplied by its display backing scale. Frames are 32-bit BGRA in sRGB. The configured minimum frame interval is 1/24 second, the cursor is hidden, and audio capture stays at the system API's default off.

Frames arrive on a serial dispatch queue. The handler checks that the sample is valid and marked complete, then locks the pixel buffer for reading. The stitcher copies the rows it needs before the buffer is unlocked and respects each frame's row stride. AppKit UI updates happen on the main thread. When capture stops, the stream output is removed and the final image is retrieved through the frame queue. PNG encoding and writing run in a background task.

### Alignment and image assembly

1. **Create a row signature.** The stitcher samples up to 28 columns per row and calculates an approximate luminance from BGRA values. The first frame establishes vertical position zero and supplies the initial image.
2. **Search for a vertical offset.** The stitcher compares the latest frame with the last accepted frame. It searches integer shifts in both directions, up to 70% of the viewport height. A sparse pass ranks all candidates and a denser pass rechecks the best 12. Unchanged frames and zero offsets add no pixels. A poor or ambiguous match keeps the last good position so a later frame can recover.
3. **Compare shared interior rows.** The score favors rows away from fixed UI at the top and bottom of the viewport. For large offsets the excluded margin shrinks to preserve enough shared rows for matching. Changes in the viewport, repetitive text patterns, or a large jump can make a match ambiguous.
4. **Extend the assembled image.** The stitcher tracks the current frame's vertical position and the highest and lowest captured rows. Moving back through captured content updates the position without duplicating rows. The stitcher adds pixels only when the capture extends beyond the assembled image.
5. **Replace temporary edge rows.** The outer eighth of a frame supplies replaceable rows at the ends of the assembled image. When a later overlapping frame extends an end, interior pixels from that frame replace the stale edge rows. This prevents fixed horizontal strips near viewport edges from appearing at successive joins. The very first and last visible rows can still contain fixed UI if it was inside the selected area.
6. **Constrain the image size.** The default height ceiling is the smaller of 50,000 pixels and the height corresponding to 128 MiB of raw image rows at the selected width. At least one frame is allowed. If another extension would exceed the ceiling, the app keeps the previous assembled image. Total process memory can exceed the raw row budget during PNG encoding.

`CaptureImage` is a value containing the dimensions and ordered row bands. At export, `PNGWriter` assembles the rows into a Core Graphics image and encodes it with Image I/O. The output contains one sRGB image and is written atomically to the chosen path. Until a PNG is written, the capture is held in memory. Quitting the app releases any unsaved capture.

## Verification

### Offline checks

Run `swift run StitchChecks` from the project directory. The executable reports **All stitching and PNG checks passed.** on success and exits with a failure when a check fails. It exercises:

- Forward and reverse scrolling, including moving through already captured rows.
- Unchanged frames, lost overlap, and later recovery.
- The image size ceiling and preservation of previously captured rows.
- Repeated fixed horizontal bands at viewport edges.
- Buffers with padded rows, and decoding the result as one PNG with the expected dimensions.

### Manual capture check

1. Open a long document with distinctive text or numbered rows in a browser or a native app. If you have a second display, repeat the check there.
2. Select a region inside the document. Confirm the outline follows the selection and that mouse and trackpad input still reach the target app.
3. Scroll down several times, back up, then down past the previous extent. Save the result.
4. Open the PNG in Preview. Confirm the first and last expected areas are present, the text has no repeated rows or horizontal bands at joins, and the blue outline is absent.
5. Repeat with a deliberate jump, then return toward the last captured content and confirm capture resumes. Separately test **Cancel Capture** and closing and reopening the save dialog.

The offline checks validate the stitching and encoder. The manual check covers the window, permissions, ScreenCaptureKit stream, and target app behavior.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The app opens but no window appears | Find the viewfinder in the macOS menu bar. Open the installed `.app` bundle from Finder if necessary. |
| Permission is denied or no frames arrive | Confirm Screen Recording permission for the installed copy, then quit and reopen it. Try capturing an ordinary visible window to distinguish a permission issue from protected content. |
| The capture loses overlap or stops getting taller | Scroll back slowly toward the last good frame. Keep enough shared content visible and avoid moving, resizing, or changing zoom in the target window. Check the menu for the image size limit. |
| Horizontal bands appear or text is split | Use the current build, choose a rectangle inside the scrollable content, exclude fixed toolbars or status bars, and use smaller scroll movements. For a bug report, include the target app, display scale, and a non-sensitive example showing where the band occurs. |
| The screen region contains other windows or popups | Move them out of the selected rectangle. Capture reads the composited display region, so another app that covers it may appear in the image. |
| The PNG cannot be saved | Choose a writable destination with enough free disk space. The pending result remains available through **Save Screenshot…** after a save error or dismissal. |
| The script cannot find Swift or the macOS SDK | Check `xcode-select -p`, `swift --version`, and `xcrun --show-sdk-version`. Install or select the Apple developer tools before retrying. |
| An older build still appears after rebuilding | Quit Scroll Capture, verify which app bundle you built, and open the installed copy by its path. The default build location is `dist` unless you set `SCROLL_CAPTURE_APP_PATH`. |

## Where to make changes

For menu and workflow changes, start in `App.swift`. For screen coordinates, overlays, or capture issues, check the picker, outline, and display stream in that order. Keep image alignment and export independent of AppKit. For stitching bugs, reproduce the frame sequence with a synthetic check in `Checks/`, verify PNG output, then repeat the manual check in the affected app.
