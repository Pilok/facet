# Architecture

```mermaid
flowchart LR
  subgraph Facet["Facet (SwiftUI MenuBarExtra)"]
    AM[AppModel]
  end
  subgraph Core["FacetCore (pure, unit-tested)"]
    DP[DeviceProfile] --- AE[ApplyEngine]
    PS[PresetStore] --- PL[PresetLibrary]
    AS[ApplyScheduler]
    FC[FocusController] --- FS[FocusSearch]
    SH[Sharpness]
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
  CLI[facet-cli] --> UVC
  CLI --> RF
```

| Module | Role |
|---|---|
| `FacetCore` | Everything that can be tested without a camera: device profile, conversions, presets and their JSON store, apply engine, arrival coalescing, focus search, sharpness metric. Talks to hardware only through the `UVCDevice` protocol. |
| `FacetHardware` | `IOKitUVCDevice` (UVC `GET_CUR`/`SET_CUR` on the control pipe), `DeviceMonitor` (IOKit plug and unplug notifications, wake), `FrameGrabber` (the one AVFoundation session, shared through `CameraLease`) and `Refocuser` (Vision face detection). |
| `Facet` | The menu bar app. `AppModel` owns the state; what the menu says about the camera follows `StatusModel` (FacetCore, tested). |
| `facet-cli` | Hardware checks from the terminal. |

## One camera queue

Every write to the camera (preset apply, slider move, refocus) goes through `ApplyScheduler`, which runs one item at a time on a single camera handle. Nothing ever overlaps an apply, and the preset is read when its write runs, so the latest choice wins.

## Apply flow

1. `DeviceMonitor` reports an arrival (plug, app launch with the camera present, wake).
2. `ApplyScheduler` waits 800 ms; a newer arrival in that window replaces the older one, so a burst applies once. Choosing a preset applies at once and cancels any arrival still waiting. An arrival applies a second time 3 s later, because the C1 can undo writes made while it boots (see `uvc-control-map.md`).
3. `ApplyEngine` writes each control of the preset in profile order, clamped to its range: auto modes are switched off before the manual controls they lock. It reads every value back, retries the mismatched ones once, and reports `ok`, `mismatched` or `disconnected`.

Settings that the camera resets at power-up (power line filter, white balance auto, focus auto) are written on every apply. Only focus auto is visible: it is the Autofocus switch, stored in each preset and on by default. While it is on, the fixed focus is not written and Refocus is not offered.

## Refocus flow

`Refocuser` uses the shared video session at 1080p, finds the largest face once (else the centred 40 %), then `FocusController` switches focus auto off, sweeps Focus Absolute over the profile's range (110 to 255 on the C1) in steps of 16 and around the best position in steps of 4, and measures the variance of the Laplacian on that region after each move. It keeps the sharpest position. When every position scores about the same (dark or featureless scene) the sweep is refused rather than parking the lens on an arbitrary value. On any error the focus value from before the sweep is written back. The camera is released when the sweep ends, unless the preview still uses it.

## Preview and histogram

`PreviewModel` holds the camera while the menu window is on screen (`WindowVisibility`) and the C1 is connected. One loop opens and closes it, so quick openings never overlap. `CameraLease` opens the session for its first user and closes it after the last: Refocus and the preview share it. The histogram is computed on one frame out of three, on one pixel out of eight in each direction.

## Why the extension unit is off-limits

The Opal C1 exposes a vendor Extension Unit (id 4) whose controls are undocumented. Facet never addresses it: no profile entry points to it, and `IOKitUVCDevice` refuses any request to unit 4.

## Adding a camera

Add a `DeviceProfile` with the USB ids, the VideoControl interface number and a control table (UVC selector codes from the UVC 1.1 tables, ranges from `GET_MIN`/`GET_MAX`). Nothing else depends on the Opal C1.

If no new frame arrives for 2 s the session is closed and opened again.

## Preset changes

`ApplyScheduler.change` applies the choice at once, then runs the autofocus restart in the same queue, unless a newer choice arrived. Within the boot window after a plug-in the choice is applied a second time, like an arrival. Quitting waits for the queue (2 s at most), so the lens is never left blurred.
