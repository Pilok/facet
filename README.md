# Facet

A tiny menu bar app for the Opal C1 webcam.

Facet re-applies your camera settings (exposure, white balance, saturation, focus and a few more) every time the camera is plugged in, keeps a handful of presets, and offers a one-click **Refocus**. It talks to the camera through standard UVC controls only, opens the camera only while its menu is open or, in Auto, while another app uses it, and uses no network.

Facet is an independent project. It is not affiliated with, endorsed by or supported by Opal Camera Inc.

<!-- Screenshot: to add -->

## What it does

- **Applies a preset on plug-in, on launch and after the Mac wakes.** Every value is read back; if one does not stick, Facet retries once and then shows a warning icon.
- **Presets**: pick one in the menu, move a scale (the image changes live), save, create, rename, delete. Presets live in `~/Library/Application Support/Facet/presets.json`. If that file is damaged, Facet keeps it next to the new one as `presets.json.bad-<date>`; if it cannot be read, Facet says so and never writes over it.
- **Live preview and histogram** (red, green, blue and luma) while the menu is open. Its two ends light up when part of the image is too dark or burnt. Click the histogram to enlarge it. The camera is released when the menu closes. Needs camera access.
- **Autofocus**: the camera's own, on by default, stored in each preset, and run again after each preset change (a short blur). Turn it off for a fixed focus.
- **Refocus** (fixed focus only): sweeps the lens and keeps the sharpest position, measured on your face when one is found, else on the centre of the image.
- **Auto**: set the image the way you like it, click **Create the Auto target** while facing the camera, then **Auto**. Facet keeps your face as bright and as warm as the target, in small steps, by adjusting exposure, brightness and white balance. It works while the menu is open or another app uses the camera, and never turns the camera on otherwise. It needs a visible face.
- **Flicker filter**: 50 or 60 Hz, chosen from your Mac's region. Change it in the grid menu if artificial light flickers in the image.
- **Out of the way**: once Facet knows your camera, its icon leaves the menu bar with it and comes back with it. To see the menu without the camera, open Facet again from the Finder.
- **Launch at login** and a **light mode**, from the grid menu at the top right.

## Limits

- Opal C1 only (other UVC cameras can be added through a device profile, see `docs/architecture.md`).
- No image processing: highlights and shadows and background blur are planned for a later version.
- The vendor app overrides the camera settings while it runs. Quit it to use Facet.

## Build and install

Requirements: macOS 14 or later, Xcode with Swift 6.

```bash
swift test                 # unit tests
./scripts/render-menu.sh   # draws the menu into dist/menu, no camera needed
./scripts/measure-menu.sh  # opens the real menu with a fake camera and measures its window
./scripts/build-app.sh     # builds and signs dist/Facet.app
cp -R dist/Facet.app /Applications/
```

Signing: copy `Local.env.example` to `Local.env` and set `SIGN_IDENTITY` to one of the identities listed by `security find-identity -v -p codesigning`. Without it the app is signed ad hoc, which is enough on the Mac that built it.

For maintainers, `./scripts/release.sh` makes the disk image to publish, for Apple silicon and Intel: signed with a Developer ID certificate, notarized by Apple, then checked. What it needs once per Mac is at the top of the script. `--draft` skips the notarization.

`facet-cli` is a small command-line companion for hardware checks: `swift run facet-cli read`, `set <control>=<value>`, `apply-seed`, `watch`, `refocus`.

## Documentation

- `docs/uvc-control-map.md`: the camera's controls and how they were measured.
- `docs/architecture.md`: modules and flows.

## License

MIT, see `LICENSE`.
