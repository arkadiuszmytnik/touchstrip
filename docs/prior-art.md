# Prior art

TouchStrip is not the first tool for this panel on macOS. This page lists the earlier work, so that you
can pick what suits you and see where ideas came from.

The overview reflects the state on 30 December 2026. It is based on reading repositories, not on
running them, and these projects move quickly: check each one for its current features and license.
TouchStrip contains no code copied from any of them.

## Touch drivers and display tools

| Project | License | Approach |
|---|---|---|
| [ajvwhite/MacXeneonEdgeTouchDriver](https://github.com/ajvwhite/MacXeneonEdgeTouchDriver) | MIT | Seizes the controller, posts `CGEvent`s, restores cursor and focus; tests and CI |
| [mrnocreativity/xeneon-wch-touchscreen-driver-macos](https://github.com/mrnocreativity/xeneon-wch-touchscreen-driver-macos) | MIT | Fork of the above with support for several panels, paired by touch |
| [ymlaine/TouchscreenDriver](https://github.com/ymlaine/TouchscreenDriver) | MIT stated in the README | Small single-file driver with click and drag |
| [MorganZ/xeneon-edge-touch-macos](https://github.com/MorganZ/xeneon-edge-touch-macos) | MIT | Menu bar app, distributed as a disk image |
| [mrchess/edgewise](https://github.com/mrchess/edgewise) | MIT | Menu bar driver with long press and momentum scrolling |
| [taywrobel/xeneon-edge-macos](https://github.com/taywrobel/xeneon-edge-macos) | MIT | Touch core with scrolling and edge gestures |
| [brenoca/xeneon-touch](https://github.com/brenoca/xeneon-touch) | MIT | Compact Swift driver |
| [joshsorenson/edge-touch](https://github.com/joshsorenson/edge-touch) | None found | Rust app with single-finger gestures, notarized according to its README |
| [Myseri/xeneon-edge-multitouch-macos](https://github.com/Myseri/xeneon-edge-multitouch-macos) | MIT in `userspace/` only | Python daemon and DriverKit experiments, with a detailed diagnostic log |
| [PaulFoulon/edgebar](https://github.com/PaulFoulon/edgebar) | GPL-3.0 | Its own touch firmware for multi-touch, plus picture settings |
| [scyto/xeneon-touch](https://github.com/scyto/xeneon-touch) | GPL-3.0 | DriverKit native touch; multi-touch through a small USB bridge board |
| [chill1Penguin/macos-xeneon-edge-multitouch](https://github.com/chill1Penguin/macos-xeneon-edge-multitouch) | GPL-3.0 | Native multi-touch through a virtual digitizer; needs modified panel firmware |

## Dashboard apps for the strip

These draw their own content on the panel and most bring their own touch handling. If you want custom
widgets rather than Apple's, look here.

| Project | License |
|---|---|
| [Seol-JY/xeneon-edge-companion](https://github.com/Seol-JY/xeneon-edge-companion) | MIT |
| [kemalandic/edgecontrol](https://github.com/kemalandic/edgecontrol) | MIT |
| [Shadowhusky/xeneon-toolbox](https://github.com/Shadowhusky/xeneon-toolbox) | MIT |
| [fdussert/fremkit](https://github.com/fdussert/fremkit) | MIT |
| [Vardek](https://vardek.app/) | Closed source, free; relies on ajvwhite's driver for touch |

## Native external touch on macOS 27

macOS 27 has an undocumented path that accepts an external digitizer as a real touchscreen. It is
explored for other panels by [TouchBind](https://github.com/meganemura/touchbind),
[housi-native-touch](https://github.com/chenye168/housi-native-touch) and
[SWIFT-Virtual-Touch-Driver](https://github.com/kduma-OSS/SWIFT-Virtual-Touch-Driver). TouchStrip does
not use it.

## What TouchStrip does differently

The difference is one of focus and engineering choices more than of single features, many of which
exist elsewhere.

- **Built around the native desktop widgets**, with no dashboard of its own.
- **No restricted entitlement, no firmware change, no system modification.** Touch itself uses
  only public interfaces of macOS, and the price is that it is single-finger and arrives as mouse
  events. The enlarged picture, brightness and hiding the cursor use private functions of macOS,
  as the README says.
- **Logic separated from hardware.** Parsing, calibration, mapping and gesture recognition are pure
  code with unit tests, including a replay of a session recorded on the real panel.
- **Built-in ways to check it**: a test screen, five-point calibration, a `diagnose` report and a
  `selftest` of event injection.

## Credit

These ideas appeared in earlier projects before TouchStrip:

- Seizing the controller and posting `CGEvent`s from user space: ajvwhite, ymlaine, MorganZ, mrchess
  and others.
- Restoring the cursor after a touch: ajvwhite and others.
- Long press as right click, and momentum scrolling: mrchess, taywrobel and Seol-JY.
- The explanation of why the digitizer stays silent:
  [TinyUSB issue 4346](https://github.com/hathach/tinyusb/issues/4346), the Myseri diagnostic log and
  the scyto [how-it-works](https://github.com/scyto/xeneon-touch/blob/main/docs/how-it-works.md) notes.

If something here is wrong or your project is missing, please open an issue.
