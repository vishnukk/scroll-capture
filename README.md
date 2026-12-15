# Scroll Capture

Scroll Capture is a macOS 14 or later menu bar app that turns manual vertical scrolling into one long PNG. It captures a selected screen region, so you can use it in a browser, editor, or other Mac app.

## Use Scroll Capture

1. Open **Scroll Capture.app**. Open the target app and scroll to where you want the image to start.
2. Click the **viewfinder** in the macOS menu bar and choose **Select Region…**. On first use, enable **Scroll Capture** in **System Settings → Privacy & Security → Screen & System Audio Recording**, then reopen it if macOS asks.
3. Drag over the part of the window that scrolls. Select a region on one display and keep fixed toolbars, sidebars, and scrollbars outside it when possible. Press **Esc** to cancel selection.
4. Wait for the menu bar icon to change to a **record circle**. The blue outline shows the selected area while you scroll with your mouse or trackpad. Scroll gradually so each view overlaps the previous one. You can scroll in either direction.
5. Open the menu and choose **Finish and Save…**, then choose where to save your PNG. **Cancel Capture** discards the current capture. If you close the save dialog, use **Save Screenshot…** in the menu to reopen it.

If an **exclamation mark** appears in the menu bar, check the menu for the reason. For lost overlap, slowly scroll back toward the last captured area. If you reached the image size limit, save the captured portion and start another capture for the rest.

## Build and run

From the source folder on a Mac with the Xcode Command Line Tools installed, run:

```sh
./script/build_and_run.sh
```

This builds and opens `dist/Scroll Capture.app`. Use `--build-only` to build without launching, or `--verify` to build, launch, and check that a process is running. Run `swift run StitchChecks` for the offline stitching and PNG checks.

See the [developer guide](docs/DEVELOPER_GUIDE.md) for first-time setup, installation, a clean reinstall, architecture, testing, and troubleshooting.

## License

Scroll Capture is available under the [MIT License](LICENSE).
