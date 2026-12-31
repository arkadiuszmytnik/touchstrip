# Hardware notes

Facts about the 14.5 inch 2560 x 720 touch strip sold as the Xeneon Edge, as seen from macOS.

**Measured** means observed on one unit on 30 December 2026 with a MacBook Pro (Apple M5 Pro) running
macOS 27.2.1 (26B131), connected over USB-C. **Reported** means published by others and not checked
here. Sections are measured unless marked otherwise.

## USB topology

The panel contains a USB 2.0 hub (`1a40:0801`) with two full-speed devices behind it:

| Device | Manufacturer string | ID | HID interfaces |
|---|---|---|---|
| "XENEON EDGE" | CORSAIR | `1b1c:1d0d` | One vendor interface |
| "TouchScreen" | wch.cn | `27c0:0859`, bcdDevice `0x0150` | Digitizer, absolute mouse, vendor |

The second device is the touch controller. The picture arrives separately over DisplayPort (USB-C
alternate mode).

## Controller: the three HID interfaces

The full descriptors are at [the end of this page](#report-descriptors).

### Digitizer (usage page `0x0D`, usage `0x04` Touch Screen)

- Input report `0x0D`, 54 bytes: ten finger collections of 5 bytes (tip switch 1 bit, 3 bits padding,
  contact ID 4 bits, X 16 bit `0...16383`, Y 16 bit `0...9599`), then scan time (16 bit) and contact
  count (8 bit).
- Feature report `0x0A`: contact count maximum. Reading it returns `0a 0f`, that is 15, although
  there are only ten finger collections.
- Feature report `0x21` (Device Configuration): Device Mode (usage `0x52`) and Device Identifier
  (usage `0x53`).
- The layout resembles a Windows Precision Touch device.
- **It sent no input reports on macOS**, also with two fingers down.

### Absolute mouse (usage page `0x01`, usage `0x02`)

Input report `0x07`, 7 bytes. This is the only interface that sent data.

| Byte | Content |
|---|---|
| 0 | Report ID `0x07` |
| 1 | Buttons; bit 0 set while a finger is down (bits 1 and 2 are declared, bits 3 to 7 are padding) |
| 2, 3 | X, little endian, declared `0...16383`, left to right |
| 4, 5 | Y, little endian, declared `0...9599`, top to bottom |
| 6 | Wheel, relative signed byte; always 0 in the recording |

Example: `07 01 80 03 ca 05 00` is finger down at X = `0x0380` = 896, Y = `0x05CA` = 1482.

The physical ranges in the descriptor (21.69 cm by 9.06 cm) do not match the panel. Normalize by the
logical range.

### Vendor (usage page `0xFF0A`, usage `0xFF`)

Input report `0x50` and output report `0x51`, 63 data bytes each. It stayed silent during the touch
test. Its protocol is unknown.

## The other device (`1b1c:1d0d`)

One HID interface, usage page `0xFF1B`, usage `0x91`, report ID 1, 63 data bytes in and out.
TouchStrip does not use it.

## Host access

- macOS attaches `AppleUserHIDEventDriver` to the mouse and digitizer interfaces.
- All three controller interfaces could be opened, and seized with `kIOHIDOptionsTypeSeizeDevice`,
  without root. While seized, touching the panel clicks nothing. The test program was started from
  another application, so this alone does not show which privacy permission a standalone app
  needs. That was measured later, see "Privacy permissions, as seen here".
- Left alone, macOS treats the mouse interface as an absolute pointer that is not bound to the strip.
- With TouchStrip running, taps, double taps, long presses, drags and flicks made with a finger were
  recognized, and taps landed within 3 mm of their targets without calibration.
- Apple's desktop widgets accept injected `CGEvent` clicks: a click on the Clock widget on the strip
  opened the Clock app. A click on the status menu's slider moved it.

## Touch behaviour

Recorded with a short tool that showed targets on the strip and logged raw reports (595 reports, seven
prompts). The recording is the test fixture in `Tests/TouchStripCoreTests/Fixtures`.

| Property | Result |
|---|---|
| Report rate | One report every 8 ms (125 Hz) while a finger is down |
| Lift-off | One final report with bit 0 cleared and the last coordinates |
| X seen | 12 to 16384 on an edge-to-edge swipe; 16384 exceeds the declared maximum by 1, so clamp |
| Y seen | Within `0...9599` |
| Linearity | Linear. Error against five targets up to 0.5 % of the width (about 12 px) and 1.8 % of the height (about 13 px, about 2 mm), in both directions, so within finger precision |
| Short tap | 30 to 70 ms (4 to 8 reports), no coordinate jitter |
| Two fingers | One stream of points (X 8355 to 10512): a single contact is tracked |

The targets sat at 15 % and 85 % of the height and showed no systematic squeeze of the Y axis there.
The very edges were not measured.

## Why there is no multi-touch (reported)

Others have found that the controller's firmware stays in mouse mode depending on how the host reads
the USB string descriptors during enumeration. This was reproduced on development boards
([TinyUSB issue 4346](https://github.com/hathach/tinyusb/issues/4346)). That macOS reads them this way
in the kernel, before any driver can act, is the conclusion of project authors
([scyto, how-it-works](https://github.com/scyto/xeneon-touch/blob/main/docs/how-it-works.md)), not
something Apple has stated. Sending the Device Mode switch from macOS is reported to be accepted and
ignored.

## Firmware quirk: reading Device Mode

Reading feature report `0x21` returns garbage. With a 16 byte buffer:

```
a1 01 21 03 00 00 10 00 01 09 56 81 02 09 54 15
```

With a 3 byte buffer: `a1 01 21`. The start echoes the SETUP packet of the GET_REPORT request
(bmRequestType `A1`, bRequest `01`, wValue `0x0321`, wLength `0x10`), followed by what looks like a
piece of the report descriptor. The mode therefore cannot be read back; it can only be inferred from
which interface sends reports. Nothing was written to the device.

## Display

### EDID

| Field | Value | Note |
|---|---|---|
| Name | "XENEON EDGE" | |
| Vendor, product | `0x0E58`, `0xED00` | Used to find the display |
| Manufacture date | Week 23 of 2011 | Generic and wrong |
| Image size | 34 cm by 20 cm (CoreGraphics: 340 x 201 mm) | Wrong: the 32:9 panel is about 354 x 100 mm, so any PPI computed from EDID is off |
| Largest vertical size | 1080 lines, pixel clock 148.5 MHz | Advertises 1920 x 1080 on a 720 line panel |

### Modes

- Active: 2560 x 720 points and pixels (1x), 60 Hz, `modeID` 28. This mode is **not** in the list
  returned by `CGDisplayCopyAllDisplayModes`, with or without the hidden-modes option.
- The list has 29 modes, 55 including hidden ones. The largest visible one is 1920 x 1080.
- The only listed mode with the panel's full width is 1280 x 360 points HiDPI (2560 x 720 px) at
  60 Hz, `modeID` 70, flagged as not usable for the desktop (`isUsableForDesktopGUI` is false,
  `ioFlags` `0x1`).
- Colour formats advertise RGB at 8 and 10 bits; the active format was not determined.
- The system reports rotation as supported.

### Enlarging the picture

Measured with a virtual display made through the `CGVirtualDisplay` classes of CoreGraphics, which
needed no entitlement and no password.

- A virtual display with one mode of 1920 x 540 points and double density comes up at 3840 x 1080
  pixels. Windows on it are drawn at twice the size: a capture of 400 x 60 points was 800 x 120
  pixels with detail at the level of single pixels.
- Made to mirror it (`CGConfigureDisplayMirrorOfDisplay`), the strip shows that desktop, and macOS
  drives the panel in another mode by itself: the I/O Registry then gave 1920 x 1080 for the
  panel, which is not its shape, and the list of modes had a new entry, number 74, 1920 x 540 at
  double density.
- Asking for mode number 28 again with `CGSConfigureDisplayMode` puts the panel back at
  2560 x 720 at 60 Hz while the mirroring stays. The picture then arrives scaled once, by macOS.
- A mirroring strip reports bounds of its own with the size of its own mode at the origin of the
  mirrored desktop, has no `NSScreen`, and counts as online but not active.
- Wallpaper and widgets of the strip were on the enlarged desktop too. Brightness over DDC/CI
  works under the mirror. Once, right after the change of mode, a reading failed.
- Double density has a lower limit. 1888 x 531 points came up at double density. Virtual displays
  of 1707 x 480, 1600 x 450 and 1280 x 360 points list a mode at double density and come up
  without it, and asking for the one of 1280 x 360 by number ended in error 1001. After such a
  refusal further virtual displays made by the same process did not come online.
- Undoing it by ending the mirroring and then releasing the display leaves the strip at
  2560 x 720 in its place after about two seconds. A process killed with signal 9 while the strip
  mirrored its display left the strip in the same state within one second.
- Switching it on with those waits takes about five seconds.
- After the Mac had slept for a minute the virtual display was the same one, and two seconds
  after waking the strip mirrored it, in the mode of the mirror. Whether macOS had kept the
  mirroring or the app of that time had made it again by then is not known. The enlarged desktop
  was at (1512, 0), to the right of the built-in display, where macOS puts a new display, and not
  at (-1920, 442) where it had been put, and it stayed there.
- After a sleep of four and a half minutes, with a trace of the app: macOS had ended the
  mirroring. Half a second after waking the strip was not listed at all. 0.9 s later it was, in
  mode 26 (1920 x 1080), mirroring nothing, with the virtual display still there at (1512, 0).
  Mirrored again with its place and asked for mode 28, the strip showed the enlarged desktop
  where it had been, 6.6 s after waking, and brightness read as before. The size of the mode was
  told at each of those looks. The notices came in this order: the displays woke up, the Mac woke
  up 0.3 s later, then two reconfiguration callbacks.
- `CGConfigureDisplayOrigin` for the virtual display, set for the session while the strip mirrors
  it, moves that desktop within a second. The mirroring and the mode stay, and brightness is still
  read. The bounds of the virtual display and of the mirroring strip have the same origin.
- Displays put to sleep for 13 s with the Mac awake (`pmset displaysleepnow`): no reconfiguration
  callback arrived when they went dark. Asked from another process in that time, the strip
  reported no mirroring and the main display reported asleep. On waking the mirroring, the mode
  and the place were as before. `NSWorkspace.screensDidWakeNotification` came first and a
  reconfiguration callback 0.4 s later.
- From that callback on, `CGDisplayCopyDisplayMode` returned nothing for the strip inside the app
  that had been running, at each of ten looks over 16 s. `CGSGetCurrentDisplayMode` gave its
  number, 28, in the same process, and a process started then read 2560 x 720. The number is 74
  while the panel is in the mode of the mirror. The mode was told again at the first look after
  the mirroring had been ended, 1.5 s later, in the same process.
- With the cable pulled, plugged in again and then moved to another port of the Mac, the strip
  showed the enlarged picture again each time, as seen on the strip. Read afterwards: the strip
  mirrored a virtual display with a new number, at the place it had before, in the mode of the
  panel, and brightness read as before.

### Closed lid

On a MacBook Pro (Mac17,9) under macOS 27.2.1:

- `IOPMrootDomain` has the entries `AppleClamshellState` and `AppleClamshellCausesSleep`. With
  the lid open and the strip connected both read No.
- Closing the lid with the strip as the only display left the Mac awake, and the whole desktop
  moved to the strip. This was seen on the strip, and it is what `ClosedLid` is for.
- From a process without privileges, `IOServiceAddInterestNotification` for the general interest
  of `IOPMrootDomain` was registered, and `IOPMFindPowerManagement` opened a connection. Sleep
  itself was not asked for in that trial.
- `kIOPMMessageClamshellStateChange` is `0xE0034100`, printed by a C program built against the
  SDK. Swift does not see the macro.
- In the source of the kernel (`iokit/Kernel/IOPMrootDomain.cpp` of xnu),
  `sendClientClamshellNotification` writes both entries and returns before that while no lid
  exists, which is set only when a lid reports open or closed. So a Mac without a lid has
  neither entry. Not checked on one.

The lid was then closed once with TouchStrip running, only the strip connected and the picture
enlarged. Times are those of the trace, which stand still while the Mac sleeps, and of the
power log (`pmset -g log`), which has whole seconds.

- With the lid open, the looks found the built-in display, the strip and the display made in
  software, and none of them asleep: neither the strip that mirrors nor the display made in
  software tells that it sleeps while it is awake. The strip is listed while it mirrors.
- The app was told of a change of the displays 0.3 s after it (`DisplayLocator` waits that long
  for quiet). The built-in display was gone, and the display made in software was the main
  display, at (0, 0), with the strip mirroring it. No sign came after that one, so the message
  about the lid had arrived by then. The look 1.6 s later read the lid as closed and found the
  strip and the display made in software.
- `IOPMSleepSystem`, called from the app without privileges, was taken. The power log has
  `Entering Sleep state due to 'Software Sleep pid=...'` with the process of the app. The
  notice that the Mac goes to sleep reached the app 9 ms after the call. The log has the
  displays turned off within about a second of the call and the Mac asleep about five seconds
  after it.
- The lid was opened a second after the Mac had fallen asleep, and the Mac woke up at once. The
  log names the processor of the keyboard and the trackpad as the reason, and `powerd` noted
  `com.apple.powermanagement.lidopen`. The app was told that the displays woke up and 0.3 s
  later that the Mac did. Its look 1.9 s after the first of the two read the lid as open and
  found all three displays.
- macOS had put the enlarged desktop to the right of the built-in display, at (1512, 0), as
  after the sleep above. It was back at (-1920, 442) 4.3 s after the displays woke up.
- The strip alone was trusted again 16 s after the last look that followed the waking.

## DDC/CI

Measured through the private `IOAVService` functions of IOKit on Apple Silicon. Brightness was read
with Get VCP and set with Set VCP: a set of 21 read back as 21 and a set of 40 as 40, at the first
attempt each time. For contrast only Get VCP was sent.

| Item | Value |
|---|---|
| I2C chip address (7 bit) | `0x37` |
| Data address | `0x51` |
| Brightness, VCP `0x10` | Maximum 100 |
| Contrast, VCP `0x12` | Maximum 100 |

A request for brightness is `82 01 10 AC`. The replies, read 50 ms after the request:

| Feature | Reply | Reading |
|---|---|---|
| `0x10` brightness | `6E 88 02 00 10 00 00 64 00 14 D4` | 20 of 100 |
| `0x12` contrast | `6E 88 02 00 12 00 00 64 00 21 E3` | 33 of 100 |

### Finding the display in the I/O Registry

Each display has one `DCPAVServiceProxy` entry, whose `Location` property is `External` or
`Embedded`. It carries no identifiers of the display. Those are on an `IOMobileFramebufferShim` entry,
in `DisplayAttributes` under `ProductAttributes`: `LegacyManufacturerID` 3672 (`0x0E58`), `ProductID`
60672 (`0xED00`), `ProductName` "XENEON EDGE". The display controller links the two:

| Entry | Parent entry name (strip) | Parent entry name (built-in display) |
|---|---|---|
| `IOMobileFramebufferShim` | `dispext0` | prefix `disp0` |
| `DCPAVServiceProxy` | `dispext0:dcpav-service-epic:0` | `disp0:dcpav-service-epic:0` |

The number in `dispext0` belongs to the connection, so it has to be looked up, not assumed.

## Privacy permissions, as seen here

Seen with the app bundle installed in `~/Applications` and signed with a self-signed certificate:

- Without Input Monitoring the HID manager does not present the mouse interface of the controller
  at all. Nothing is refused: the interface is simply absent.
- Input Monitoring granted while the app runs does not reach it. `IOHIDCheckAccess` kept answering
  as it did at launch, and a new instance of the app got the new answer at once.
- Accessibility granted while the app runs is seen without a restart.
- A rebuild signed with the same certificate keeps both permissions.

## Reported by others, not checked here

- macOS often starts the strip in 1920 x 1080, which stretches the picture.
- Some units have a 719 line panel behind a 720 line timing, which blurs the picture
  ([xeneon-edge-blur-fix](https://github.com/Algoinde/xeneon-edge-blur-fix)).
- On macOS 27.3 one user saw the Y axis compressed near the edges
  ([issue](https://github.com/mrnocreativity/xeneon-wch-touchscreen-driver-macos/issues/5)).
- Colours can be controlled over DDC/CI, and brightness also over the `1b1c:1d0d` HID interface.
- In standby the touch controller disappears from USB, so touch cannot wake the panel.

## Not yet verified

- Whether a display override file adds usable modes of the panel itself, such as 1920 x 540 at
  double density. Not tried: it needs an administrator, and the mirrored virtual display does the
  same without one.
- The enlarged picture with the strip as the display of a closed MacBook for longer than the
  two seconds above, with the strip as the main display, with a second external display, and on
  a rotated strip.
- `ClosedLid` beyond the one trial above: the switch turned on, a key pressed with the lid
  closed, a lid closed while the displays are asleep and whether that wakes them, and a second
  display or a dock. How long a display behind a dock stays unlisted after waking or docking,
  which the 15 s of the second look are a guess at. Whether the strip that mirrors and the
  display made in software tell that they are asleep when they are.
- Anything about the lid on a Mac without one.
- How long the running app is told no mode for the strip after the displays woke up. After the
  sleep of the Mac above it was told, but macOS had ended the mirroring by then.
- Whether macOS refuses a place for the enlarged desktop that leaves a gap to its neighbour.
- The enlarged picture from any other mode of the strip than 2560 x 720 with a point for every
  pixel. TouchStrip leaves a strip in such a mode as it is.
- Whether macOS remembers a mirroring or a rotation that the user chose while the virtual display
  was there, and brings it back when that display is made again. TouchStrip makes at most three
  displays within a minute, so it cannot go round on that.
- Whether this unit has the 719 line blur.
- Coordinate mapping when the display is rotated.
- Accuracy at the very edges of the panel.
- The calibration screen.
- Touch right after a sleep or a replug. The picture was checked there, see "Enlarging the
  picture".
- Anything on macOS 27.3 or later, on Intel Macs, or on another unit.

## Report descriptors

As published in the I/O Registry (`ioreg -r -c IOHIDDevice -l`).

### Controller, digitizer (704 bytes)

```
050d0904a101850d050d0922a102094215002501750195018102950381010951
7504250f95018102050126ff3f7510550e6511093035004679088102267f2546
8a0309318102050dc00922a10209421500250175019501810295038101095175
04250f95018102050126ff3f7510550e6511093035004679088102267f25468a
0309318102050dc00922a1020942150025017501950181029503810109517504
250f95018102050126ff3f7510550e6511093035004679088102267f25468a03
09318102050dc00922a102094215002501750195018102950381010951750425
0f95018102050126ff3f7510550e6511093035004679088102267f25468a0309
318102050dc00922a1020942150025017501950181029503810109517504250f
95018102050126ff3f7510550e6511093035004679088102267f25468a030931
8102050dc00922a1020942150025017501950181029503810109517504250f95
018102050126ff3f7510550e6511093035004679088102267f25468a03093181
02050dc00922a1020942150025017501950181029503810109517504250f9501
8102050126ff3f7510550e6511093035004679088102267f25468a0309318102
050dc00922a1020942150025017501950181029503810109517504250f950181
02050126ff3f7510550e6511093035004679088102267f25468a030931810205
0dc00922a1020942150025017501950181029503810109517504250f95018102
050126ff3f7510550e6511093035004679088102267f25468a0309318102050d
c00922a1020942150025017501950181029503810109517504250f9501810205
0126ff3f7510550e6511093035004679088102267f25468a0309318102050dc0
27ffff0000751095010956810209541500257f950175088102850a0955950125
0fb102c0050d090ea10185210922a100095209531500250a75089502b102c0c0
```

### Controller, absolute mouse (80 bytes)

```
05010902a10185070901a1000509190129031500250175019503810275019505
81030501093075109501550e6511350046790826ff3f81020931468a03267f25
810209381581257f750895018106c0c0
```

### Controller, vendor (38 bytes)

```
060aff09ffa101855009ff15002600ff7508953f8106855109ff15002600ff75
08953f9106c0
```

### Other device, vendor (32 bytes)

```
061bff0991a101850119002aff00150026ff007508953f8102190029ff9102c0
```
