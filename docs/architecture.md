# Architecture

```mermaid
flowchart LR
  subgraph Facet["Facet (SwiftUI MenuBarExtra)"]
    AM[AppModel] --- AP[AutoPilot]
  end
  subgraph Core["FacetCore (pure, unit-tested)"]
    DP[DeviceProfile] --- AE[ApplyEngine]
    PS[PresetStore] --- PL[PresetLibrary]
    AS[ApplyScheduler]
    FC[FocusController] --- FS[FocusSearch]
    SH[Sharpness]
    AL[AutoLoop] --- AK[AutoLook]
  end
  subgraph HW["FacetHardware (IOKit, AVFoundation, Vision)"]
    UVC[IOKitUVCDevice]
    DM[DeviceMonitor]
    RF[Refocuser] --- FG[FrameGrabber]
  end
  AM --> AS --> AE --> UVC
  AM --> PS
  DM --> AM
  AM --> RF --> FC
  RF --> SH
  AP --> AL
  AP --> FG
  CLI[facet-cli] --> UVC
  CLI --> RF
```

| Module | Role |
|---|---|
| `FacetCore` | Everything that can be tested without a camera: device profile, conversions, presets and their JSON store, apply engine, arrival coalescing, focus search, sharpness metric. Talks to hardware only through the `UVCDevice` protocol. |
| `FacetHardware` | `IOKitUVCDevice` (UVC `GET_CUR`/`SET_CUR` on the control pipe), `DeviceMonitor` (IOKit plug and unplug notifications, wake), `FrameGrabber` (the one AVFoundation session, shared through `CameraLease`) and `Refocuser` (Vision face detection). |
| `Facet` | The menu bar app. `AppModel` owns the state, `MenuLayout` what the menu shows (never saved, never sent to the camera); what the menu says about the camera follows `StatusModel` (FacetCore, tested). |
| `facet-cli` | Hardware checks from the terminal. |

## One camera queue

Every write to the camera (preset apply, slider move, refocus) goes through `ApplyScheduler`, which runs one item at a time on a single camera handle. Nothing ever overlaps an apply, and the preset is read when its write runs, so the latest choice wins. A setting being dragged has one write waiting at most (`latest`), which takes the last value.

Each USB request is given up after 1 s (`IOKitUVCDevice.requestTimeout`; the C1 answers in 1 to 2 ms). A timeout counts as a disconnection: the work under way stops at that request, the handle is opened again for the next one, and the menu says that the C1 is not responding, with Reapply. In the log, a `disconnected` write without an `unplugged` line is such a camera.

## Apply flow

1. `DeviceMonitor` reports an arrival (plug, app launch with the camera present, wake).
2. `ApplyScheduler` waits 800 ms; a newer arrival in that window replaces the older one, so a burst applies once. Choosing a preset applies at once and cancels any arrival still waiting. An arrival applies a second time 3 s later, because the C1 can undo writes made while it boots (see `uvc-control-map.md`).
3. `ApplyEngine` writes each control of the preset in profile order, clamped to its range: auto modes are switched off before the manual controls they lock. It reads every value back, retries the mismatched ones once, and reports `ok`, `mismatched` or `disconnected`.

Settings that the camera resets at power-up (power line filter, white balance auto, focus auto) are written on every apply. Two of them can be changed. The power line filter (50 or 60 Hz, in the grid menu) depends on where the Mac is: `Preferences` holds it, the Mac's region gives the first value (`PowerLine.usual`), and `ApplyEngine` writes it whatever the preset holds. Presets still carry a `powerLine` value, which no longer counts. Changing it writes that control alone. Focus auto is the Autofocus switch, stored in each preset and on by default. While it is on, the fixed focus is not written and Refocus is not offered.

## Presets file

`PresetStore.load` says where the library comes from. A damaged file is moved aside as `presets.json.bad-<timestamp>`, then Facet starts from the seed preset. When it cannot be moved, or when the file cannot be read at all (its permissions, for example), the store is blocked: `save` throws until the next launch, because the presets in memory are not the user's. A change that leaves the library as it was writes nothing. Every lookup goes by name, so a name used twice in a file edited by hand is numbered when it is read (`PresetLibrary.normalize`).

## Refocus flow

`Refocuser` uses the shared video session at 1080p, finds the largest face once (else the centred 40 %), then `FocusController` switches focus auto off, sweeps Focus Absolute over the profile's range (110 to 255 on the C1) in steps of 16 and around the best position in steps of 4, and measures the variance of the Laplacian on that region after each move. It keeps the sharpest position. When every position scores about the same (dark or featureless scene) the sweep is refused rather than parking the lens on an arbitrary value. On any error the focus value from before the sweep is written back. The camera is released when the sweep ends, unless the preview still uses it.

## Menu bar icon

Without the camera, the icon disappears 5 s after the menu is closed. Facet keeps running, at no cost, because it has to see the camera come back to apply the preset. Opening Facet again from the Finder shows the icon once more. On a Mac where Facet has never seen a C1 (`Preferences.hasSeenCamera`), the icon stays and the menu asks to plug one in: otherwise a first launch without the camera would look like an app that does not start. SwiftUI writes `isInserted` back on every update, so `FacetApp` only lets real changes through: publishing the same value loops for ever.

## Menu window size

The root of the menu has one height, rounded up to a whole point (`FittedPanel`), and scrolls when the screen is too short. macOS follows that height only in part: the `MenuBarExtra` window of an app built by SwiftPM does not shrink, and no window grows during a drag. The menu is then centered in a window of the wrong height, and everything shifts. `WindowVisibility`, the background of the menu, sets the window to the menu's height in the same layout pass and keeps its top in place, so no image shows the gap.

## Menu movements

Two parts of the menu change height: the histogram (`ExpandingGraph`, 300 ms) and the settings (`ExpandingTools`, 265 ms). Each has its own clock, `Travel`, which runs from 0 to 1 at 120 Hz along a smoothstep and stops when it arrives. Turned back on the way, it starts from where it is and takes √distance of the full time. With Reduce Motion it jumps. SwiftUI animations are not used here: the window would not follow them. `Tests/FacetTests/motion.csv` holds the curves of the validated design.

## Preview and histogram

`PreviewModel` holds the camera while the menu window is on screen (`WindowVisibility`) and the C1 is connected. One loop opens and closes it, so quick openings never overlap. If no new frame arrives for 2 s the session is closed and opened again. After a plug-in the loop waits 5 s before it opens the video, and the menu says that the C1 is starting (see `uvc-control-map.md`). `CameraLease` opens the session for its first user and closes it after the last: Refocus and the preview share it. The histogram is computed on one frame out of three, on one pixel out of eight in each direction. It also counts the pixels where detail is lost: luma at 15 or less, or any colour at 248 or more. From 1 % of the image, the matching end of the graph turns coral; it is full at 10 %.

## Auto mode

The target is a `Look` (mean luma, and log2 of red over blue, on the middle of the largest face) stored with a copy of the settings it was measured with, in the optional `auto` field of `presets.json`. The file version stays 1, so older files load.

`AutoLoop` (tested on a fake camera and clock) decides when to look, `AutoLook` what to change, `AutoPilot` connects them to the camera:

- **Menu open**: measures every 0.6 s, on the session the preview already holds.
- **Another app has the camera running** (`CameraActivity`, CoreMediaIO, needs no camera access): opens the camera, corrects until three steady measures, releases it, looks again 30 s later. A round lasts 12 measures at most (about 7 s), because Facet cannot see that a call has ended while it holds the camera; an unfinished correction goes on after a 3 to 4 s pause. macOS also reports Facet's own stream, for 1 to 2 s after it stops, so the question is only asked 3 s after Facet let the camera go.
- **Otherwise** the camera stays off. No face, no correction.

Brightness moves first, by at most 5 units and half the error at a time, so that noise does not make it swing. Exposure moves one step when brightness reaches its limit, with brightness offset by the expected gain.

Corrections write only the controls that change, through the camera queue. They never go through a preset change, which would blur the image to restart the autofocus. A write is refused once the user has left Auto. Auto starts again from the target's settings when chosen and after each plug-in; its adjustments are never saved.

Measures and corrections are logged as numbers, under the category `auto` (see Logs).

## Logs

`Log.swift` holds the two categories: `camera` (plugged in, unplugged, result of each apply, video on and off) and `auto` (measures, corrections). No preset name and no serial number is written.

```bash
/usr/bin/log show --last 1h --predicate 'subsystem == "io.github.pilok.facet"'
```

A camera that vanishes from USB was either unplugged or restarted by itself. The kernel tells them apart: at a real unplug the USB-C port logs `Clearing connection UUID`, then `Incrementing connection count` when the cable comes back; at a restart it logs neither. These lines need `--info`. The full path matters: in zsh, `log` alone is a shell built-in.

## Why the extension unit is off-limits

The Opal C1 exposes a vendor Extension Unit (id 4) whose controls are undocumented. Facet never addresses it: no profile entry points to it, and `IOKitUVCDevice` refuses any request that is not for unit 1 or 3 (`UVCUnitKind.isReachable`, tested).

## Adding a camera

Add a `DeviceProfile` with the USB ids (the video is found by them too, see `modelID`), the VideoControl interface number and a control table (UVC selector codes from the UVC 1.1 tables, ranges from `GET_MIN`/`GET_MAX`). Its units must be allowed in `UVCUnitKind.isReachable`: check first that they are a Camera Terminal and a Processing Unit. Nothing else depends on the Opal C1.

## Preset changes

`ApplyScheduler.change` applies the choice at once, then runs the autofocus restart in the same queue, unless a newer choice arrived. Within the boot window after a plug-in the choice is applied a second time, like an arrival. Quitting waits for the queue (2 s at most), so the lens is never left blurred.
