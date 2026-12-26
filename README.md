<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/hero.webp">
  <img src="docs/images/hero-animated.webp" alt="Facet, an app for the Opal C1, with its menu open under the menu bar: live preview, histogram, preset, Auto and the settings">
</picture>

# Facet

A tiny menu bar app for the Opal C1 webcam.

Facet re-applies your camera settings (exposure, white balance, saturation, focus and a few more) every time the camera is plugged in, keeps a handful of presets, and offers a one-click **Refocus**. It talks to the camera through standard UVC controls only, opens the camera only while its menu is open or, in Auto, while another app uses it, and uses no network.

Facet is an independent project. It is not affiliated with, endorsed by or supported by Opal Camera Inc.

![The Facet menu three times: with the histogram enlarged, with every setting in a list, and in Auto](docs/images/menus.webp)

*The real menu, drawn without a camera: a photo takes the place of the video, and the histogram is measured on it.*

## Install

You need an Opal C1 and macOS 14 or later, on Apple silicon or Intel. Facet was built and tried with one C1, on Apple silicon and macOS 27.3. The Intel version has not been tried yet: [tell us](https://github.com/Pilok/facet/issues/new/choose) how it goes.

1. Quit Opal Composer: it overrides the camera settings while it runs.
2. Download `Facet-<version>.dmg` from the [latest release](https://github.com/Pilok/facet/releases/latest), open it and drag Facet onto Applications.
3. Open Facet from Applications and plug in your C1. Its icon is in the menu bar.
4. Open the menu and allow camera access. Facet needs it for the preview, Refocus and Auto. Presets are applied without it.

The app is signed and notarized by Apple.

**Updates**: Facet uses no network, so it cannot tell you about a new version. On GitHub, choose Watch, Custom, Releases to hear about them. To update, quit Facet and replace it in Applications: your presets stay.

## Uninstall

1. In the grid menu at the top right, turn off **Launch at login**, then choose **Quit Facet**.
2. Move Facet from Applications to the Trash.
3. To remove your presets, your settings and the camera permission as well:

```bash
rm -r ~/Library/Application\ Support/Facet
defaults delete io.github.pilok.facet
tccutil reset Camera io.github.pilok.facet
```

The camera itself keeps nothing: it goes back to its own settings when you unplug it.

## What it does

![Close-up of the menu: the seven settings above the exposure scale, and the histogram](docs/images/details.webp)

- **Applies a preset on plug-in, on launch and after the Mac wakes.** Every value is read back; if one does not stick, Facet retries once and then shows a warning icon.
- **Presets**: pick one in the menu, move a scale (the image changes live), save, create, rename, delete. Presets live in `~/Library/Application Support/Facet/presets.json`. If that file is damaged, Facet keeps it next to the new one as `presets.json.bad-<date>`; if it cannot be read, Facet says so and never writes over it.
- **Live preview and histogram** (red, green, blue and luma) while the menu is open. Its two ends light up when part of the image is too dark or burnt. Click the histogram to enlarge it. The camera is released when the menu closes. Needs camera access.
- **Autofocus**: the camera's own, on by default, stored in each preset, and run again after each preset change (a short blur). Turn it off for a fixed focus.
- **Refocus** (fixed focus only): sweeps the lens and keeps the sharpest position, measured on your face when one is found, else on the centre of the image.
- **Auto**: set the image the way you like it, click **Create the Auto target** while facing the camera, then **Auto**. Facet keeps your face as bright and as warm as the target, in small steps, by adjusting exposure, brightness and white balance. It works while the menu is open or another app uses the camera, and never turns the camera on otherwise. It needs a visible face.
- **Flicker filter**: 50 or 60 Hz, chosen from your Mac's region. Change it in the grid menu if artificial light flickers in the image.
- **Out of the way**: once Facet knows your camera, its icon leaves the menu bar with it and comes back with it. To see the menu without the camera, open Facet again from the Finder.
- **Launch at login** and **About Facet**, from the grid menu at the top right.

## Limits

- Opal C1 only (other UVC cameras can be added through a device profile, see `docs/architecture.md`).
- No image processing: highlights and shadows and background blur are planned for a later version.

## Build from source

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

## Contributing

Bug reports, tries on other Macs and small pull requests are welcome: see `CONTRIBUTING.md`.

## Credits and trademarks

Developed by [Benoit Rondeux](https://x.com/Pilok) ([Pilok](http://www.pilok.com)), with the help of Codex for UX/UI and Claude for development.

The portrait in the pictures comes from [a video by Katrin Bolovtsova](https://www.pexels.com/video/a-woman-in-a-video-call-while-staying-at-home-4053048/) on Pexels. She has no link with Facet. The MIT License does not cover the portrait.

Opal and Opal C1 are trademarks of their owner, named here only to say which camera Facet works with. Mac and macOS are trademarks of Apple Inc. Other names belong to their owners.

## License

MIT, see `LICENSE`. The software comes without any warranty. It contains no third-party library.
