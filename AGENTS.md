# Facet: instructions for coding agents

macOS menu bar app (Swift 6, SwiftUI `MenuBarExtra`, macOS 14+) for the Opal C1 webcam. Read `README.md` for what it does, `CONTRIBUTING.md` for how a change is proposed, and `docs/architecture.md` before touching anything outside the views.

## Commands

```bash
swift test                    # 164 tests, under a second once built, no camera needed
scripts/render-menu.sh all    # draws the menu in 36 states, light and dark, into dist/menu/{en,fr}/*.png, and checks 34 behaviours
scripts/measure-menu.sh       # opens the real menu for 20 s with a fake camera: window height, clicks, keyboard; add 27.3 for a recent SDK
PICTURE=photo.jpg scripts/readme-images.sh  # draws the pictures of the README, docs/images/*.webp, from the real menu
scripts/build-app.sh          # builds and signs dist/Facet.app
scripts/release.sh --draft    # makes dist/release/Facet-<version>-draft.dmg, both architectures, Developer ID, not notarized
```

`render-menu.sh` needs no camera and opens nothing on screen. Use it to look at every visual change, in `en` and in `fr`. Its limits: a flat colour instead of the video (or a photo, with `PICTURE=<file>`), and no window. `render-menu.sh all name` draws only the states whose name contains `name`.

`measure-menu.sh` covers what the renders cannot show: run it after any change to a height, a movement, the root of the menu or its keyboard. It has its own bundle id and home folder, and touches neither the camera nor the installed app. **Run it with the screen locked**, once without argument and once with `27.3`: with the screen unlocked, its menu does not open, and an icon shows up in the user's menu bar. It opens the menu with a private AppKit selector, which must stay in `Tools/`. The app must keep the SDK that `swift build` records (14.0): linked with a recent one, the menu draws about 30 images a second during a movement instead of 100. The real video and VoiceOver are checked in the installed app, by a person with a C1.

## Where things are

| Files | Content | For a design change |
|---|---|---|
| `Sources/Facet/MenuView.swift`, `AboutView.swift`, `PreviewSection.swift`, `PresetSection.swift`, `SettingsSection.swift` | The views, from top to bottom | Free to change |
| `Sources/Facet/Identity.swift`, `Controls.swift` | Colours, the F, icons, buttons, switch, scale | Free to change |
| `Sources/Facet/MenuLayout.swift` | What is open, selected or asked in the menu; never saved. `light` is not offered to the user: that look is not finished | Add presentation state here, not in `AppModel` |
| `Sources/Facet/Motion.swift`, `MenuWindow.swift` | The two movements, the height of the window | Measure before and after with `measure-menu.sh` |
| `Sources/Facet/Resources/{en,fr}.lproj/Localizable.strings` | Texts; the keys are the English strings | Every new text goes in both |
| `Sources/Facet/AppModel.swift`, `PreviewModel.swift`, `AppDelegate.swift`, `FacetApp.swift`, `AutoPilot.swift`, `DeviceSlot.swift`, `Log.swift` | State and wiring | Read it, change it only if the view needs new state |
| `Sources/FacetCore`, `Sources/FacetHardware` | Tested logic, camera access | Leave alone |
| `Tools/ReadmeImages` | The page behind the README pictures. The portrait is not in the repository: its licence allows it in a composition, not on its own | Never add a photo from Opal or another brand |
| `Tools/RenderMenu` | Fake camera and sample presets for `render-menu.sh` | Add a state there when a design adds one |
| `Tools/MeasureMenu` | Bench for the real menu | Add a check there for a new gesture or shortcut |

## What the menu must keep

- **`WindowVisibility` as the background of the whole menu.** It tells the app when the menu is open (the camera is only on then) and keeps the window as tall as its content, in the same image. macOS does not do it alone: without it, the whole menu shifts by up to 114 pt when a part closes, and by 25 pt when Cancel and Save appear during a drag. It also refreshes what is under the pointer once a pull-down menu closes: without it, the first click on an answer to "Save first?" is lost every other time.
- **A fixed height for the preview, whole points for the root.** The window takes its size from ideal heights, and a video layer has none.
- **Shortcuts on visible buttons.** carried only by an item of the preset menu, Command-S had no effect. It sits on Save.
- **All the states**: camera connected or not, camera access denied, no image, preset edited (`isDirty`), autofocus on or off (off shows the position and Refocus), Auto (sliders show the values but are locked), measuring, refocusing, dismissable notice, mismatch, Opal Composer running.
- **The disabled rules** (`isBusy`, `isAuto`, `connected`): they stop a slider from writing in the middle of another camera operation.
- **Our own scale, not `Slider`**: it rounds and clamps before `model.set`, and does not jump when the thumb is caught.
- **`AppModel` is an `ObservableObject`, `PreviewModel` another one.** The preview publishes several times a second: observe it only in the small views that need it, or the whole menu is redrawn each time.
- **`iconInserted` in `FacetApp`** only lets real changes through. A plain `$model.iconVisible` binding loops for ever and takes a full core.
- **Histogram**: coral ends from 1 % of the image, full at 10 %. These thresholds were validated by the maintainer.

## Camera safety, no exception

- Never send any request to Extension Unit 4 (undocumented, could damage the camera). `IOKitUVCDevice` only lets units 1 and 3 through (`UVCUnitKind.isReachable`): never widen that list without the maintainer's go.
- Never send `GET_DEF`: on the C1 it writes the factory value.
- Every write goes through `ApplyScheduler`. Never open a second camera handle or a second video session.
- Never derive a UVC selector from a `bmControls` bit index.

## Repository rules

- Never commit personal presets, a camera serial number, an Apple team ID, a signing identity or any Opal Composer file. The identity is read from `Local.env`, which git ignores.
- Commits use the repository's own git identity. Check `git config user.email` before the first commit: the history is public. In the maintainer's checkouts it must be the GitHub noreply address.
- Work on a branch. Pushing to this repository, merging into `main` and making it public each need the maintainer's go. From a fork, open a pull request.
- Test first for anything in `FacetCore`. Add a line to `CHANGELOG.md` for what a user can see.
- `scripts/release.sh` without `--draft` sends the app to Apple: only on the maintainer's go. Never launch `dist/release/Facet.app`: it has the bundle id of the installed app.
- Do not install into `/Applications` or quit the running app: installing restarts Facet and drops unsaved settings, so the person who uses that Mac does it.

## Working in parallel

Two agents never share a checkout. Take a worktree:

```bash
git worktree add ../facet-design -b design
cp Local.env ../facet-design/    # git-ignored: without it the app is signed ad hoc and macOS asks for camera access again
```
