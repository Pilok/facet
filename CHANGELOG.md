# Changelog

## 0.1.0 (unreleased)

- New menu design. New app icon and menu bar icon.
- One setting at a time under the preset, or all of them in a list. The histogram is a button: click it to enlarge it. Both open and close without moving what is above them.
- Precise scales: drag, click, arrow keys, or hold Shift for a tenth of the speed.
- Unsaved changes show Cancel and Save under the settings; Command-S saves. Choosing another preset or Auto asks whether to save them first. New, Rename and Delete ask in the menu itself, and a name can be typed at once; Escape cancels.
- The grid menu holds the list, the Auto target, the flicker filter, launch at login, About and Quit.
- About Facet takes the place of the menu: version, author, licence and trademarks. Close or Escape brings the menu back.
- "The C1 is not responding" has its own alert, with Reapply. A camera that hangs is given up after 1 s: it no longer blocks Facet until the next launch.
- Menu bar app for the Opal C1: applies the last-used preset on plug-in, launch and wake, with read-back verification and one retry.
- Presets: select, live sliders, save, new, rename, delete; JSON store with atomic writes and recovery of unreadable files.
- A presets file that can be neither read nor moved aside is left as it is: Facet says so and saves nothing until the next launch.
- Two presets of the same name in an edited presets file: the second one gets a number.
- Auto mode: keeps the face at a chosen brightness and warmth while the light changes.
- Live preview and RGB histogram while the menu is open, with the share of the image that is too dark or burnt, in whole percents.
- A camera plugged in while the menu is open is left alone for 5 s before its video opens: "The C1 is starting…".
- The menu window follows the height of its content when the camera is plugged or unplugged.
- The menu bar icon leaves with the camera and comes back with it. Until a first C1 is plugged in, it stays, and the menu asks for the camera.
- Autofocus runs again after a preset change, even one made in the second that follows the plug-in.
- Autofocus switch, on by default and stored in each preset. Automatic white balance switched off before manual values are written.
- Flicker filter at 50 or 60 Hz, chosen from the Mac's region, with a setting in the grid menu. It belongs to the Mac: every preset follows it, whatever value it holds.
- One-shot Refocus on the detected face or the image centre, restoring the previous focus on failure.
- One serial queue for every camera write: a newer preset always wins over a pending plug-in apply, and sliders never interleave with a refocus.
- Refocus refuses a dark or featureless scene instead of guessing.
- Disk image signed and notarized by Apple, for Apple silicon and Intel. Not tried on an Intel Mac yet.
- `facet-cli` for hardware checks. English and French.
