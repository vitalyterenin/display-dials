# Display Dials

A macOS menu bar app for display brightness, Night Shift and light/dark appearance.
Point at a display and press the brightness keys to adjust it.
Move the warmth slider fully left to turn Night Shift off; move right to turn it on
and adjust its warmth. Press **Option–Command–N (⌥⌘N)** to toggle the macOS appearance.

![Display Dials panel with a single slider from Off to Warmer and a More options button](docs/assets/panel.png)

## Install

[Download DisplayDials.dmg](https://github.com/vitalyterenin/display-dials/releases/latest/download/DisplayDials.dmg)

Requires an **Apple Silicon Mac with macOS 13 or later**. The warmth slider also
requires available Night Shift support; appearance switching works independently.
The permanent download always contains the current release.

1. Open the DMG and drag **Display Dials.app** onto **Applications**.
2. Eject the disk image and open the installed app. A writable location such as
   `~/Applications` also works.
3. Releases use a persistent self-signed certificate and are not notarized. If macOS blocks the first
   downloaded launch, use **System Settings > Privacy & Security > Open Anyway**.

## Use the slider

Click the sun in the menu bar to open or close the panel. A normal launch or
application reopen shows it; automatic launch at login stays quietly in the menu bar.

- **Off:** the leftmost of 10 positions disables Night Shift. A disabled system
  always appears at this endpoint, regardless of its remembered warmth.
- **Warmer:** the other nine positions enable Night Shift and select increasing
  strength. Each new tick applies immediately while dragging, before mouse release.
  Keyboard and accessibility changes also apply immediately.
- **Status:** `On · …%`, `Off`, `Unavailable`, or an error. The percentage is the
  system's normalized warmth, not calibrated kelvin or a brightness measurement.
- **More options (…):** Toggle Light / Dark Appearance, Brightness Keys Follow
  Pointer, Launch at Login, Updates, and Quit Display Dials.

The slider remains usable when Night Shift is off. It is disabled only when the
system API or Night Shift is unavailable. Hover over the status for details.
A failed change shows an error and reconciles the control with the actual system.

The app changes Night Shift globally and preserves its schedule. Settings persist
when the app quits; macOS schedules and other utilities can subsequently change
its enabled state. Turning it off leaves macOS's remembered warmth intact. Opening
or polling the panel never changes settings or rounds an external strength value.
The warmth slider works independently of display brightness.

## Adjust the display under the pointer

**Brightness Keys Follow Pointer** defaults to on and remembers your choice.
The feature starts working once macOS grants Accessibility access.

1. If access is missing, open **More options (…) > Allow Brightness Keys in Accessibility…** and allow
   Display Dials in **System Settings > Privacy & Security > Accessibility**.
   Return to the app. A checkmark beside **Brightness Keys Follow Pointer**
   means the feature is active. A dash means it is waiting for access or a retry.
2. Point at the display you want to change. Press or hold the brightness keys
   (F1/F2, or Fn–F1/Fn–F2 if your top row sends standard function keys).
   You do not need to click or switch active windows.
3. Turn off **Brightness Keys Follow Pointer** to return control to macOS.
   If another utility intercepts brightness keys, enable this feature in only one app.

If you used an ad hoc development build, macOS may still show its old permission.
Remove the old Display Dials entry from Accessibility and add the installed
release once. If access is already granted, use **Retry Brightness Keys** when
that command appears.

macOS handles the built-in panel, mirrored displays and modified shortcuts.
For external displays, Display Dials tries native brightness control and DDC/CI.
When hardware control is unavailable, the app smoothly dims that display in
software. On supported SDR displays, the pointer dims with the image down to
black. Keep the pointer on that display and press brightness up to bring the
image back. The upper limit is the monitor’s existing brightness. With active
HDR or unavailable color tables, a window dims the image and the system
pointer may stay bright.
Turning off the feature, quitting or changing the display configuration clears
software dimming. Hardware changes remain on the display.

## Switch the macOS appearance

Press **Option–Command–N (⌥⌘N)** to toggle the system light/dark appearance while
Display Dials is running, including when its panel is closed or another app is
active. The physical N key works with other keyboard layouts too. Switching starts
on key press; holding the key does not repeat it. Overlapping requests during a
change are ignored.
You can also choose **More options (…) > Toggle Light / Dark Appearance**.
This changes macOS appearance independently of Night Shift.

On first use, allow Display Dials to control **System Events** in the macOS
Automation prompt. If denied, enable it in **System Settings > Privacy & Security
> Automation**, then try again. This appearance shortcut needs no Accessibility or Input Monitoring access.
No permission is requested merely by launching the app or running diagnostics.
If another app owns the shortcut, the menu shows **⌥⌘N Unavailable — Retry**;
release the combination in that app and retry, or use the menu action.

## Launch at login

Use **More options (…) > Launch at Login**. The app does not register itself
without this action. Turning it off prevents future login launches and leaves the
current process running. The checkmark reflects macOS Login Items.

If approval is required, use **Allow in System Settings…** and allow the app in
**System Settings > General > Login Items & Extensions**. Names vary by macOS
version. This preference needs an app installed on a writable disk; it is disabled
inside a read-only DMG and in diagnostic/smoke modes.

## Updates

Open **More options (…) > Updates**. **Check for Updates…** checks immediately.
**Automatically Check for Updates** and **Automatically Install Updates** default
to enabled and respect saved choices. The installation control is disabled while
automatic checks are off. **Version** shows the running app version.

Sparkle checks the [signed stable feed](https://vitalyterenin.github.io/display-dials/appcast.xml)
on a four-hour schedule while the app runs. Installation can wait for quit or
permission. One signed DMG serves manual downloads and updates; there is one stable
channel and only the current DMG is retained. GitHub Releases hosts the download;
GitHub Pages hosts the signed feed. Sparkle system profiling is disabled.

From **0.6.8**, the app and updater keep the same certificate-bound signing
identity across releases. Users do not install or trust a certificate. Display
Dials uses Accessibility for brightness keys only. It does not request Input
Monitoring or Screen Recording.
Appearance switching requests Automation access to System Events; optional
launch-at-login approval is managed by macOS as described above.

The app displays its running bundle version. Source metadata in
[release.json](release.json) does not prove that a release has been published.

## Remove

1. If **Launch at Login** is enabled, turn it off in **More options (…)**.
2. Choose **More options (…) > Quit Display Dials**.
3. Move **Display Dials.app** from Applications (or its installed location) to Trash.

Quitting or removing the app leaves the current Night Shift settings in place.
To turn Night Shift off first, move the slider fully left before quitting.
Its macOS schedule remains active.

## Privacy

Display Dials does not collect or send usage statistics. There is no statistics
prompt or analytics transport. See [privacy and network activity](docs/privacy.md)
for details about update requests.

## Troubleshooting and diagnostics

Night Shift access uses the private CoreBrightness API. A future macOS change or
unsupported display configuration can make it unavailable. Other utilities and
macOS's schedule can override settings. The panel refreshes immediately after app
actions and on opening, and polls every five seconds while visible; external
changes can take several seconds to appear. Closing the panel stops this polling.
The app is intended for direct distribution and is not ready for the Mac App Store.

After building, run these read-only checks from the repository root:

```sh
app_binary="$HOME/Library/Developer/DisplayDials/Display Dials.app/Contents/MacOS/DisplayDials"
"$app_binary" --diagnostics
"$app_binary" --status
"$app_binary" --smoke-test
"$app_binary" --smoke-test --snapshot /tmp/display-dials-panel.png
```

`--status` queries an already running 0.6.8-or-later app for its own Night Shift,
login-item and update state. From 0.6.12 it also reports shortcut registration and
appearance-change errors. Builds with pointer-based brightness report
`brightnessKeysEnabled`, `brightnessKeysActive`, `softwareDimmedDisplays` and
`gammaDimmedDisplays` (the subset using color tables).
It does not launch the app. Other diagnostic commands
run in the caller's context.

These modes do not change Night Shift, start the updater or register login items.
Snapshot writing is best-effort; check that the file exists.

Maintained by Vitaly Terenin. Report issues through
[this repository's issue tracker](https://github.com/vitalyterenin/display-dials/issues),
with the app/macOS versions, reproduction steps and read-only diagnostics.

## Build and further documentation

Building requires Swift 6+, Python 3 and Xcode or Command Line Tools. The first build
fetches the pinned Sparkle 2.10.1 dependency. From the repository root:

```sh
bash scripts/test.sh
bash scripts/build-app.sh
open "$HOME/Library/Developer/DisplayDials/Display Dials.app"
```

The default bundle is under `~/Library/Developer/DisplayDials`, and the SwiftPM cache
is under `~/Library/Developer/DisplayDials/Build`, outside Documents to avoid file
provider metadata invalidating signatures. `build-app.sh` replaces its generated
output bundle. Override locations with `DISPLAY_DIALS_OUTPUT_DIR` and
`DISPLAY_DIALS_BUILD_DIR`.

- [Implementation, test coverage and historical performance samples](docs/implementation.md)
- [Refactoring findings, implemented changes and validation](docs/refactoring-review.md)
- [Release operations and persistent signing](docs/releases.md)
- [Privacy and network activity](docs/privacy.md)

## License

Project code and assets are licensed under [MIT](LICENSE).
Bundled components retain their [third-party licenses and notices](THIRD_PARTY_NOTICES.md).
Both files are included in the DMG and in the installed app's
`Contents/Resources/Licenses` directory, including automatic updates.
