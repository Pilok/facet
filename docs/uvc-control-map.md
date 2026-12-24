# Opal C1: UVC control map

The Opal C1 enumerates as a standard UVC camera (USB `03e7:f63d`, VideoControl interface 1). Facet drives it only through standard UVC class requests (`GET_CUR` / `SET_CUR` on the control pipe), addressed to two units:

| Unit | Id |
|---|---|
| Camera Terminal | 1 |
| Processing Unit | 3 |
| Extension Unit (vendor) | 4: **never addressed** |

## Controls

| Facet control | UVC control (unit) | Selector | Bytes | Range | Facet seed | Vendor app slider |
|---|---|---|---|---|---|---|
| `exposure` | Backlight Compensation (PU) | 0x01 | 2 | 0...18 | 16 | Exposure (EV = 9 − raw) |
| `brightness` | Brightness (PU) | 0x02 | 2 | 0...255 | 145 | none |
| `contrast` | Contrast (PU) | 0x03 | 2 | 0...100 | 50 | none |
| `saturation` | Saturation (PU) | 0x07 | 2 | 0...100 | 55 | Tint / Saturation |
| `sharpness` | Sharpness (PU) | 0x08 | 2 | 0...4 | 0 | none |
| `whiteBalanceAuto` | White Balance Temperature, Auto (PU) | 0x0B | 1 | 0...1 | 0 | none |
| `whiteBalance` | White Balance Temperature (PU) | 0x0A | 2 | 2810...6500 K | 3600 | White balance (K) |
| `powerLine` | Power Line Frequency (PU) | 0x05 | 1 | 0...2 | 1 (50 Hz) or 2 (60 Hz), from the Mac's region | Antiband |
| `focusAuto` | Focus, Auto (CT) | 0x08 | 1 | 0...1 | 1 | none |
| `focus` | Focus Absolute (CT) | 0x06 | 2 | 110...255 | 146 | Focus |

Also present and not used: Hue (PU 0x06, −180...180), Gain (PU 0x04, 100...1600, `SET_CUR` refused), AE Mode (CT 0x02, left untouched), Exposure Time Absolute (CT 0x04).

## Behaviour measured on the device

- **Power-up state**: white balance auto and focus auto are on, the power line filter is off (0), every image control is at its default. Settings are lost on unplug, which is why Facet re-applies a preset on every arrival.
- **Auto modes lock manual controls**: while White Balance Temperature Auto is 1, `SET_CUR` on White Balance Temperature stalls (and `GET_CUR` fails); same for Focus Auto and Focus Absolute. Facet switches the auto mode off first, which is why the auto modes come before their manual control in the profile.
- **Writes while streaming**: accepted while another app (Photo Booth) streams the camera.
- **Answer time**: 1 to 2 ms. Facet gives up on a request after 1 s. A camera that hangs in the middle of a request has not been reproduced: that path is only tested on a fake one.
- **Focus read-back**: `GET_CUR` on Focus Absolute returns the requested value immediately after `SET_CUR`.
- **Selectors**: the order of the `bmControls` bits in the Processing Unit descriptor does not follow the selector codes. Selectors above come from the UVC 1.1 tables, never from a bit index.

## How the map was measured

The vendor app was running and the camera was polled once every 300 ms for all Camera Terminal and Processing Unit controls while each vendor slider was moved on its own. The control whose value changed, and the values seen at known slider positions (for example −2 EV and −4 EV), give the mapping and the conversion. Ranges come from `GET_MIN` and `GET_MAX`. Defaults were read once with `GET_DEF`, which must not be used again (see below).

## Why the extension unit is off-limits

Unit 4 is a vendor Extension Unit with 64 controls whose meaning is not documented. Writing to it could change the camera's firmware state in ways that are hard to undo. Facet never sends a request to it, and the IOKit layer refuses any request that is not addressed to unit 1 or 3.

## Never send GET_DEF

On the Opal C1, `GET_DEF` (0x87) on a Processing Unit control has a side effect: the camera writes the default value into the control. Measured request by request on Brightness, Saturation, 0x01 (exposure), Power Line Frequency and White Balance Temperature Auto. `GET_CUR`, `GET_MIN`, `GET_MAX` and `GET_RES` have no such effect, and the focus controls are not affected. Facet only sends `GET_CUR` and `SET_CUR`.

## Focus range

`GET_MIN` answers 0, but the camera raises any focus below 110 to 110 (read back after every write of a full sweep). The profile therefore starts at 110.

## Right after plug-in

The camera accepts writes a few milliseconds after it appears, then puts its Processing Unit controls back to factory values within the next second; focus is kept. A preset applied that early is lost. Facet waits 800 ms, applies, and applies once more 3 s later.

Opening the video that early may also make the camera restart. Seen once, with the menu open during the plug-in: video opened 0.5 s after the camera appeared, six frames received, then the C1 left USB by itself 2.6 s later and came back after 13 s. Plugged in with the menu closed (six times), it never did. Facet now waits 5 s before opening the video. With this wait, two plug-ins with the menu open kept their video until it was closed by hand. The restart was seen only once, so the cause is not proven.

## The camera's autofocus

With Focus, Auto on, the C1 refocuses by itself: from a lens moved out of focus by hand, the image is sharp again in 0.3 to 1.2 s, and sharper than with the fixed focus 146 (Laplacian variance 316 to 455 against 294 in the same session). Facet leaves it on by default. Focus Absolute reads are not a position to rely on while it is on.

It runs again only when the image is clearly out of focus. Switching Focus, Auto off and on with a roughly sharp image changes nothing (sharpness stable over 2.4 s, twice), and so does rewriting any other control. This is why `FocusController.restartAutofocus` sends the lens to 110 for 300 ms before switching the mode back on.

Two apps can stream the C1 at the same time: a 1080p session opened while Photo Booth was showing the camera got 30 frames per second, and Photo Booth kept its image.

## Effect on a face

Measured once in daylight, on the face, from exposure raw 10, brightness 110, white balance 4314 K. Luma is 0 to 255, warmth is log2 of red over blue. Every change settles within 0.5 s.

| Change | Luma (121 at start) | Warmth (+0.07 at start) |
|---|---|---|
| Exposure 12 | 83 | unchanged |
| Exposure 9 | 240 | unchanged |
| Exposure 7 | 228 | unchanged |
| Brightness +20 / -20 | 147 / 92 | unchanged |
| White balance +600 K / -600 K | 127 / 114 | +0.64 / -1.0 |

Exposure is not one even step per unit: 10 to 9 jumps from 121 to 240. `AutoLook` therefore adjusts brightness first and remembers an exposure step that had to be undone.

