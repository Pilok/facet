# Changelog

## 0.1.0 (unreleased)

- Menu bar app for the Opal C1: applies the last-used preset on plug-in, launch and wake, with read-back verification and one retry.
- Presets: select, live sliders, save, new, rename, delete; JSON store with atomic writes and recovery of unreadable files.
- Auto mode: keeps the face at a chosen brightness and warmth while the light changes.
- Live preview and RGB histogram while the menu is open, with the share of the image that is too dark or burnt.
- Prototype: shadows and highlights sliders, in the preview only.
- The menu window follows the height of its content when the camera is plugged or unplugged.
- The menu bar icon leaves with the camera and comes back with it.
- Autofocus runs again after a preset change.
- Autofocus switch, on by default and stored in each preset. Automatic white balance switched off before manual values are written; power line filter set to 50 Hz.
- One-shot Refocus on the detected face or the image centre, restoring the previous focus on failure.
- One serial queue for every camera write: a newer preset always wins over a pending plug-in apply, and sliders never interleave with a refocus.
- Refocus refuses a dark or featureless scene instead of guessing.
- `facet-cli` for hardware checks. English and French.
