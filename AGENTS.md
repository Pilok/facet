# Facet: instructions for coding agents

macOS menu bar app (Swift 6, SwiftUI `MenuBarExtra`, macOS 14+) for the Opal C1 webcam. Read `README.md` for what it does and `docs/architecture.md` before touching anything outside the views.

## Commands

```bash
swift test                    # 130 tests, under a second once built, no camera needed
scripts/render-menu.sh fr     # draws the real menu in 4 states, light and dark, into dist/menu/*.png
scripts/build-app.sh          # builds and signs dist/Facet.app
```

`render-menu.sh` needs no camera and opens nothing on screen. Use it to look at every visual change, in `en` and in `fr`. Its limits: a plain window background instead of the menu material, a flat colour instead of the video, switches drawn as in an inactive window. Real behaviour is checked in the installed app, by the user.

## Where things are

| Files | Content | For a design change |
|---|---|---|
| `Sources/Facet/MenuView.swift`, `PreviewSection.swift` | All the views | Free to change |
| `Sources/Facet/Resources/{en,fr}.lproj/Localizable.strings` | Texts; the keys are the English strings | Every new text goes in both |
| `Sources/Facet/AppModel.swift`, `PreviewModel.swift`, `AppDelegate.swift`, `FacetApp.swift`, `AutoPilot.swift` | State and wiring | Read it, change it only if the view needs new state |
| `Sources/FacetCore`, `Sources/FacetHardware` | Tested logic, camera access | Leave alone |
| `Tools/RenderMenu` | Fake camera and sample presets for `render-menu.sh` | Add a state there when a design adds one |

## What the menu must keep

- **`WindowVisibility` as the background of the whole menu.** It tells the app when the menu is open (the camera is only on then) and keeps the window as tall as its content. The menu bar window does not shrink by itself: without it, the menu floats in an empty panel when the camera is unplugged.
- **A fixed height for the preview.** The window takes its size from ideal heights, and a video layer has none.
- **All the states**: camera connected or not, camera access denied, no image, preset edited (`isDirty`), autofocus on or off (off shows the position and Refocus), Auto (sliders show the values but are locked), measuring, refocusing, dismissable notice, mismatch, Opal Composer running.
- **The disabled rules** (`isBusy`, `isAuto`, `connected`): they stop a slider from writing in the middle of another camera operation.
- **Sliders without `step`**: macOS draws one tick per value, a solid black bar on wide ranges. The bindings already round.
- **`AppModel` is an `ObservableObject`, `PreviewModel` another one.** The preview publishes several times a second: observe it only in the small views that need it, or the whole menu is redrawn each time.
- **`iconInserted` in `FacetApp`** only lets real changes through. A plain `$model.iconVisible` binding loops for ever and takes a full core.
- **Histogram**: orange ends from 1 % of the image, full at 10 %. These thresholds were validated by the user.

"Shadows" and "Highlights" (`ToneSliders`) are a trial that may be removed: a design must work without them.

## Camera safety, no exception

- Never send any request to Extension Unit 4 (undocumented, could damage the camera).
- Never send `GET_DEF`: on the C1 it writes the factory value.
- Every write goes through `ApplyScheduler`. Never open a second camera handle or a second video session.
- Never derive a UVC selector from a `bmControls` bit index.

## Repository rules

- Never commit personal presets, a camera serial number, an Apple team ID, a signing identity or any Opal Composer file. The identity is read from `Local.env`, which git ignores.
- Commits use the repository's own git identity. Check `git config user.email` before the first commit: it must be the GitHub noreply address.
- Work on a branch. Pushing, merging into `main` and making the repository public each need the user's go.
- Test first for anything in `FacetCore`. Add a line to `CHANGELOG.md` for what a user can see.
- Do not install into `/Applications` or quit the running app: installing restarts Facet and drops unsaved settings, so the user does it.

## Working in parallel

Two agents never share a checkout. Take a worktree:

```bash
git worktree add ../facet-design -b design
cp Local.env ../facet-design/    # git-ignored: without it the app is signed ad hoc and macOS asks for camera access again
```
