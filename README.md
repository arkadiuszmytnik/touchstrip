# TouchStrip

TouchStrip is a macOS menu bar app for the 14.5 inch 2560 x 720 touch strip sold as the Xeneon Edge.
It does three things for the strip on a Mac:

- **Touch that lands where your finger is.** Out of the box, macOS treats the touch layer as a
  mouse that is not tied to the strip, so touches land on the wrong display. TouchStrip takes over
  the touch controller and turns each touch into clicks and scrolling where your finger is.
- **Brightness at hand.** A slider for the backlight sits in the menu. Drag it with the mouse,
  sweep two fingers sideways on a trackpad, or slide a finger along it on the strip itself.
- **A picture you can read.** macOS shows everything on the strip at about two thirds of the size
  it has on a MacBook. TouchStrip makes it a third larger, so that the menu bar, text and widgets
  are comfortable to read, and one switch in the menu takes you back to the small picture.

It runs in user space: no kernel extension, no DriverKit, no paid developer account, no hardware or
firmware modification.

## Scope

The goal is to make the strip a good home for the **native macOS desktop widgets**. TouchStrip does
not draw a dashboard of its own.

The brightness slider speaks to the panel over DDC/CI. The larger picture is the item **Enlarge
Picture** of the menu, ticked from the start: see [Enlarged picture](#enlarged-picture) for how it
is done and what follows from that.

## Gestures

| Finger | Result |
|---|---|
| Tap | Click |
| Tap, tap | Double click (further taps keep counting) |
| Move soon after touching down | Scroll; content follows the finger, with momentum after a flick |
| Hold still, then lift | Right click |
| Hold still for 1.5 seconds | Right click, without lifting: the menu comes to a finger that waits for it |
| Hold still for a moment, then move | Drag |
| Touch while a flick is still coasting | Stops the scroll, without clicking or dragging |

A finger that has kept still for 1.5 seconds has made its right click: what it does after that is
ignored until it lifts. To drag, start moving sooner.

A click is posted when the finger lifts. After each interaction the cursor goes back to where it was,
unless you moved the mouse in the meantime. You can switch this off in the menu.

While a click, a scroll or a drag has the cursor under your finger, it is out of sight, as on any
touch screen. It has to be there, because that is where macOS delivers clicks and scrolling, but
there is nothing for it to point at. It shows again once it is back where it was, or as soon as you
move the mouse. This is the Hide Cursor While Touching switch in the menu.

The menu bar menu offers a brightness slider and the Enabled, Restore Cursor and Hide Cursor While
Touching switches. What you
set up once is under **Settings**: the test screen, five-point calibration, Reset Calibration,
Use as Display with Lid Closed (on a MacBook, see [Closed lid](#closed-lid)), Launch at Login and
Language. The state of the controller, the display and the two permissions is under
**Diagnostics**. When something needs you, such as a missing permission or a controller that cannot
be found, it is the first thing in the menu instead. The menu bar icon, a hand on the outline of
the strip, is dimmed whenever TouchStrip does not hold the touch controller.

**Settings** also holds Check for Updates… and Update Automatically, see [Updates](#updates).

The app speaks 38 languages: the 24 official languages of the European Union (Portuguese as it is
written in Portugal), and Arabic, Belarusian, Brazilian Portuguese, Catalan, Simplified Chinese,
Hindi, Icelandic, Japanese, Macedonian, Norwegian Bokmål, Russian, Serbian in Cyrillic, Turkish and
Ukrainian. It follows the language of your system, and shows English where it does not have that
one, until you pick a language under **Settings > Language**, which takes effect at once. Arabic
is laid out from right to left: the menu, the brightness slider and the test screen turn around
with it.

English and Polish aside, the translations were made and reviewed by an AI model, with the terms
macOS itself uses wherever macOS has the language, and no native speaker has read them yet.
Corrections are welcome. macOS has no Belarusian, Bulgarian, Estonian, Icelandic, Irish, Latvian,
Lithuanian, Macedonian, Maltese or Serbian, so in those ten the names Accessibility, Input
Monitoring and System Settings stay English: that is how you will find them on your Mac.

The installer asks no questions, so there is no language to choose while installing, and what it
prints is English, as the command line is. A new language is one file: copy
`packaging/Resources/pl.lproj`, translate the right-hand sides, and add the language to
`CFBundleLocalizations` in `packaging/Info.plist`. It then appears under Language by itself, and
tests check that no text is left out or left in English and that every placeholder is still there.
A word that reads the same as in English, such as OK, is named in those tests (`sameAsEnglish`).
The reason of an error that macOS words itself stays in the language of the system.

The brightness slider appears once the display has answered, and stays hidden when it does not. With
a finger on the strip, slide sideways anywhere on the row to change it, or tap the slider to jump to
a value. Two fingers moving sideways on a trackpad work the same way. A plain mouse wheel does not,
because it only scrolls up and down.

Calibration asks you to tap five crosses. It is saved only if the taps agree well enough, otherwise
it starts again. Reset Calibration removes a saved one.

With fast user switching, TouchStrip releases the controller while your session is in the background.

## Enlarged picture

macOS gives the strip one resolution that fills it: 2560 x 720, a point for every pixel. On a panel
this small the menu bar, text and widgets come out at about two thirds of the size they have on the
display of a MacBook, and System Settings offers nothing larger in the shape of the panel.

With **Enlarge Picture** ticked in the menu, the strip shows a desktop of 1920 x 540 points. macOS
draws it at double density, 3840 x 1080 pixels, and scales that down to the 2560 x 720 pixels of the
panel, the way it does for the scaled resolutions of a Retina display. Everything is a third larger,
about nine tenths of its size on a MacBook, and the panel is still driven in its own mode. It is
ticked from the start. Untick it to get the desktop of 2560 x 720 back.

What follows from how it is done:

- **You see one more display.** TouchStrip makes a display that exists in software only, named
  "Xeneon Edge (TouchStrip)", and has the strip mirror it. System Settings > Displays lists that
  display, with the strip as its mirror. It is put where the strip was, against the main display
  the same way. To move it, untick Enlarge Picture, arrange the strip and tick it again.
- **It is kept in that place.** macOS stores no place for that display, and after a sleep had it
  to the right of the main display. So TouchStrip puts it back wherever it finds it elsewhere,
  also when you drag it under System Settings while the picture is enlarged. A place it will not
  stay in is asked for three times and then left to macOS. After the main display or its
  resolution has changed, the place no longer says anything and is left to macOS as well: untick
  Enlarge Picture and tick it again.
- **Switching takes about five seconds**, in which the strip goes dark once or twice.
- **Nothing is stored in macOS.** The display goes when TouchStrip quits, and the strip is back on
  its own desktop within a second. That also holds when TouchStrip dies: tried by killing a
  process that held the enlarged picture.
- **One size.** macOS draws at double density only from a short side of about 530 points up.
  1888 x 531 worked, which is no real difference. 1707 x 480, 1600 x 450 and 1280 x 360 did not, so
  a picture larger than this one is not possible this way.
- **The picture is scaled.** Text is drawn from four times the pixels and comes out smooth, a
  little softer than at a point per pixel. A line one pixel wide is no longer exactly one pixel.
- **It relies on private parts of macOS**: the classes of CoreGraphics that make a virtual display,
  and two calls that read and set the mode of a display. Where one of them is missing, the switch
  is not in the menu, and everything else works as before.
- **Left as they are**: a strip that is rotated, which was never tried, a strip that you have made
  mirror another display, and a strip in any other mode than its own, 2560 x 720 with a point for
  every pixel. macOS lists others for it, 1920 x 1080 among them, and none of them was tried.
  The menu then shows a dash in place of the tick.
- **Checked on one Mac**, with the strip to the left of the built-in display: `selftest` passes
  under the enlarged picture, brightness works, and the wallpaper and the widgets of the strip were
  kept. Displays that went dark and came back with the Mac awake kept the enlarged picture, in its
  place. After a sleep of the Mac of four and a half minutes macOS had ended the mirroring and
  moved both displays, and the picture was enlarged again, in its place, seven seconds after
  waking. With the cable pulled, plugged in again and moved to another port of the Mac, the picture
  came back enlarged, in its place. After a sleep that began with the lid closed (see
  [Closed lid](#closed-lid)) it was back in its place four seconds after waking. Not checked: the
  strip as the display of a closed MacBook, the strip as the main display and a second external
  display. TouchStrip looks again when the
  displays change, when they wake up and when the Mac wakes up, and makes the mirroring again where
  macOS dropped it. Nothing is changed while the displays sleep, and nothing on a mode that macOS
  does not tell. What macOS keeps undoing is given up, after six changes or after the third
  display made within a minute, and the tick in the menu turns into a dash. Ticking Enlarge
  Picture again tries afresh.

`TouchStrip enlarge` shows the enlarged picture for 20 seconds without the app and reports how it
went, see [Command line](#command-line).

## Closed lid

A MacBook with its lid closed stays awake while a display is connected, and macOS moves the whole
desktop to that display. Where the strip is the only one, a strip of widgets becomes the one
screen of the Mac. TouchStrip does not let that happen unless you ask for it.

- **By default the Mac goes to sleep**, as it does when you close the lid with no display
  connected. Open the lid to wake it. A key wakes it too, and it goes back to sleep a quarter
  of a minute later while the lid stays closed.
- **Settings > Use as Display with Lid Closed** changes that: the Mac stays awake with the lid
  closed, and the strip is its display. Unticking it while the lid is closed puts the Mac to
  sleep.
- **With another display connected nothing changes.** That is what the lid was closed for: the
  desktop goes to that display, and the strip stays what it was.
- **Where another display may be on its way, TouchStrip waits.** A display behind a dock is back
  seconds after the strip when the Mac wakes, and switching its input takes it away for a
  moment. So the Mac is put to sleep at once only where the lid was open for a while with
  the strip connected and no other display. After a start of the app, after waking, right
  after the strip was plugged in, and where another display was connected, the strip has to
  stay the only display for 15 seconds first.
- **A Mac without a lid is left alone**, also where the strip is its only display. The switch
  is not in its menu.

The Mac is put to sleep a moment after the lid is closed and the built-in display is gone,
through the same call as the Sleep item of the Apple menu. TouchStrip does that only while it
runs, and only for the user who is at the Mac. While the displays are asleep it does nothing:
a lid closed then is acted on when they wake.

**Tried once, on one MacBook Pro**, with only the strip connected and the picture enlarged. Two
seconds after the lid was closed TouchStrip asked for sleep, the displays were off within a
second of that, and the Mac was asleep five seconds later. Opening the lid woke it, and the
enlarged picture was back in its place four seconds after that. Not tried: the switch turned
on, a key pressed with the lid closed, a second display or a dock, and a Mac without a lid.
That such a Mac has nothing to tell about a lid is taken from the source of the kernel of
macOS, not from such a Mac. Beyond that one trial the rule is held by tests with a played Mac.

## Status and limitations

Version 0.1.0, an early release.

- **One finger only.** The panel has a multi-touch digitizer, but on macOS it stays silent with the
  stock firmware: only its single-point mouse interface sends data, also with two fingers down.
  So there is no pinch and no two-finger gesture.
- **This is not native macOS touch.** Touches become ordinary mouse and scroll events.
- **Measured on one unit**, with macOS 27.2.1 on Apple Silicon. Other units, other macOS versions and
  Intel Macs have not been tried.
- **Partly tried on hardware.** Tap, double tap, long press, drag and flick made with a finger on the
  panel were recognized by TouchStrip. The unit tests replay recordings of the panel. Calibration,
  catching a coasting scroll, fast user switching, switching a permission off while the app runs and
  Launch at login have not been verified on hardware.
- **The installed app works with its own permissions.** Signed with the local certificate and
  installed in `~/Applications`, it took over the controller once both permissions were granted and
  the app was restarted, and it kept the permissions across a rebuild.
- **Sleep and replug were checked for the picture only**, see
  [Enlarged picture](#enlarged-picture). Whether touch carries on at once after them is
  unverified, and so is accuracy at the very edges. For the lid see [Closed lid](#closed-lid).
- **Rotation is unverified.** Only the unrotated landscape orientation has been checked on hardware.
- **A strip that mirrors another display.** Touches then land in the desktop it shows, the one of
  the mirrored display. That was checked with a mirrored display of the strip's own shape (32:9),
  which is what the enlarged picture is. Mirroring a display of another shape, such as the Mac's
  own screen, leaves bars beside the picture, and touches are then off by those bars.
- **Desktop widgets accept the injected clicks.** A tap sent with `TouchStrip tap` to Apple's Clock
  widget on the strip opened the Clock app at the first attempt. Buttons and toggles inside
  interactive widgets have not been tried.
- **Brightness works over DDC/CI.** Reading and setting it were checked on the real panel, from the
  command line and with taps and slides on the menu row sent by `TouchStrip tap` and
  `TouchStrip swipe`. It relies on private system functions that may disappear with a system update,
  in which case only brightness stops working.
- **Hiding the cursor relies on a private setting too.** macOS lets only the app in front hide the
  cursor, and TouchStrip is never in front. It asks the window server for the right to do it from
  the background, through a connection property without a public name. Where that is refused or
  gone, the switch is not in the menu and the cursor simply stays visible.
- **The enlarged picture comes in one size**, relies on private parts of macOS and was tried on
  one Mac. See [Enlarged picture](#enlarged-picture) for what it does not do and what was not
  checked.
- Like other user-space tools, it does nothing at the login screen.

## Requirements

- macOS 14 or later (only 27.2.1 has been tested)
- An Apple silicon or Intel Mac (only Apple silicon has been tested)
- The strip connected for both picture and touch (the measurements were made over USB-C)
- To build from source: a Swift 6 toolchain (Xcode or its Command Line Tools); developed with
  Xcode 27.3

## Install

Paste this into Terminal:

```sh
curl -fsSL https://github.com/arkadiuszmytnik/touchstrip/releases/latest/download/install.sh | bash
```

It downloads the latest release, checks it against the checksum published with it, copies
`TouchStrip.app` to the `Applications` folder of your account and opens it. It needs no administrator
rights and no developer tools. The first lines of [scripts/install.sh](scripts/install.sh) list
everything it changes on your Mac. Read them first if you like, as with any script you pipe into a
shell.

Once, the installer creates a self-signed certificate named `TouchStrip Local Signing` in your login
keychain and signs the app with it. macOS ties the privacy permissions of an app to its signature,
so this is what lets you grant them once and keep them across updates. Nobody else trusts that
certificate. macOS may ask whether `codesign` may use the key:
[Keep permissions across rebuilds](#keep-permissions-across-rebuilds) says what Allow and Always
Allow mean.

To update, choose **Settings > Check for Updates…** in the TouchStrip menu, or run the same line
again. See [Updates](#updates).

TouchStrip is not notarized, because that needs a paid developer account and the project is meant
to stay free for everyone. What `curl` fetches is not quarantined, so the app opens without a
warning. If you would rather download `TouchStrip.zip` from the
[releases page](https://github.com/arkadiuszmytnik/touchstrip/releases) in a browser, unpack it,
type `bash` and a space in Terminal, drag `install.sh` into the window and press Return. macOS then
refuses to open the app the first time: allow it under System Settings > Privacy & Security >
**Open Anyway**.

## Build from source

```sh
git clone https://github.com/arkadiuszmytnik/touchstrip
cd touchstrip
make app
```

This produces `build/TouchStrip.app`. Use `make install` to copy it to `~/Applications`, or `make run`
to build and open it. `bash scripts/install.sh` in a checkout does everything the installer above
does, with an app built from your copy of the source.

## Permissions

TouchStrip needs two permissions under System Settings > Privacy & Security:

| Permission | Why |
|---|---|
| Input Monitoring | Read the touch controller |
| Accessibility | Post clicks and scroll events |

Without Accessibility TouchStrip does not take over the controller, so the panel keeps behaving as it
does without the app. Accessibility counts as soon as you grant it. Input Monitoring only counts
after a restart of the app: while it is missing, the TouchStrip menu offers
**Granted it? Restart TouchStrip**.

The name of the second one depends on your macOS version:

| macOS | Where to look |
|---|---|
| 26 and earlier | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | Accessibility, and System & App Protection Override |

macOS 27.3 split the permission in two. According to third-party reports, newly installed apps that
post synthetic events need **System & App Protection Override**, while older grants are kept.
TouchStrip has not been tested on 27.3.

### Keep permissions across rebuilds

macOS ties these permissions to the code signature. The default ad hoc signature changes with every
build, so you would have to grant them again each time. A self-signed certificate keeps the identity
stable and costs nothing. The installer creates it for you. When you build from source, create it
once, before the first build you grant permissions to:

```sh
make cert
```

This puts a certificate named `TouchStrip Local Signing`, together with its private key, into your
login keychain. Nobody else trusts it: it gives the app a stable identity on your Mac. From then on
`make app`, `make install` and `make run` sign with it, and each of them prints the identity it used.
The app is always signed with the hardened runtime, so that another program cannot load code of its
own into TouchStrip and use the permissions you gave it.

When a build signs, macOS may ask whether `codesign` may use the key:

- **Allow** lets this one build sign, and macOS asks again next time.
- **Always Allow** stops the questions. The price: from then on any program running under your
  account can sign code with this key without asking, and code signed with it passes as TouchStrip
  to the privacy permissions you granted. Choose it only if you accept that.

To use a certificate of your own instead, pass its name to every target that builds, because each of
them builds and signs again: `make install SIGN_IDENTITY="My Certificate"`, and the same for
`make app` and `make run`. Or set it once for the shell with `export SIGN_IDENTITY="My Certificate"`.

If you granted permissions to an ad hoc build earlier, remove the old TouchStrip entry in System
Settings and add it again.

## Updates

TouchStrip does not connect to the network by itself. Two items under **Settings** change that, and
only GitHub is ever contacted:

- **Check for Updates…** asks GitHub for the latest release of this project. If it is newer than the
  version you run, you are asked whether to install it.
- **Update Automatically** is off until you switch it on. Then the app asks once a day, and at once
  when you switch it on, and installs a newer release without a question, which restarts
  TouchStrip. It shows nothing, also when a check or an installation fails: what went wrong is in
  `~/Library/Logs/TouchStrip/update.log`, together with what the installer printed.

Either way the app runs the installer it carries, the same script that installed it. That script
downloads the release and hands over to the installer inside it. So an update is signed with the
`TouchStrip Local Signing` identity of your Mac, your permissions stay, and the app is replaced in
the folder it is in. If you quit TouchStrip while an update is under way, it is updated and stays
closed. A copy that cannot be replaced there, because you may not write to that folder
or the app was renamed, is not updated: the check says so, and the installer from
[Install](#install) puts a copy you can update into your own `Applications` folder. If you answered
**Allow** when macOS asked whether `codesign` may use the key, it asks again for every update, also
for an automatic one.

What an update is worth trusting for: it is whatever this repository publishes as a release, fetched
over HTTPS. That is the trust your first installation rested on, and nothing more: no further
signature is checked, since the project has no paid developer identity to sign with, and the
checksum of a release only catches a broken download. If that is not enough for you, leave Update
Automatically off and read what changed before you install.

The check tells GitHub your IP address, as any connection does, and the version of TouchStrip that
asks. The download is made by `curl` and looks like any other `curl` download. The version under
**Diagnostics** is the one you run. Updates need an installed app: the bare binary and an app in
the `build` folder of a checkout have neither menu item. If you sign with a certificate of your own
(`SIGN_IDENTITY`), update with `make install` instead, because the app's own update signs with
`TouchStrip Local Signing`.

## First run

- When you build from source, install with `make install` and open the copy in `~/Applications` before
  you enable Launch at login. A login item that points into `build/` breaks when you run `make clean`.
- If the menu says `Controller: cannot open`, or touches do nothing after you granted both
  permissions, quit TouchStrip, open it again and make sure no other touch driver is running.
- Run one copy at a time. Quit the running TouchStrip from the menu bar before `make run`, which would
  otherwise only bring up the old copy, and before `TouchStrip testscreen`, which would start a second
  one that cannot take the controller.

## Uninstall

1. Turn off **Settings > Launch at Login** in the menu, then choose **Quit TouchStrip**.
2. Delete `~/Applications/TouchStrip.app`.
3. Remove the TouchStrip entries under Privacy & Security (Input Monitoring and Accessibility).
4. Remove the stored settings and calibration, and the log of the updater:
   `defaults delete io.github.arkadiuszmytnik.TouchStrip` and `rm -r ~/Library/Logs/TouchStrip`
5. Remove the certificate and its key, which the installer or `make cert` created:
   `security delete-identity -c "TouchStrip Local Signing"`

To remove only a bad calibration, choose **Settings > Reset Calibration** in the menu.

## Command line

The binary is at `build/TouchStrip.app/Contents/MacOS/TouchStrip`.

| Invocation | Behaviour |
|---|---|
| `TouchStrip` | Run the menu bar app |
| `TouchStrip testscreen` | Run the app and open the test screen, as soon as the picture is enlarged where that is switched on |
| `TouchStrip diagnose` | Print device, display, lid, brightness and permission state (no serial numbers) |
| `TouchStrip selftest` | End to end injection test without the touch hardware; needs Accessibility |
| `TouchStrip tap X Y` | Tap the strip without touching it; X and Y run from 0 to 1 across and down |
| `TouchStrip hold X Y [SECONDS]` | Rest a finger there and lift it the same way, which is a right click. With a time from 0.5 to 10 seconds it rests that long |
| `TouchStrip swipe X1 Y1 X2 Y2` | Slide across the strip the same way, from the first position to the second. Positions less than about 2 mm apart are refused, because that would be a tap or a long press |
| `TouchStrip brightness` | Print the brightness of the strip, for example `Brightness: 20 of 100` |
| `TouchStrip brightness N` | Set it to `N`, a whole number from 0 to 100, then print it |
| `TouchStrip enlarge [SECONDS]` | Show the enlarged picture without the app for 20 seconds, or for that many from 1 to 600, then put the strip back and report how it went. Quit the app first: a strip that already mirrors a display is left alone |
| `TouchStrip --version`, `--help` | Print and exit |

`make diagnose` builds the app and runs `diagnose` for you. When you start the binary
from a terminal, macOS may attribute permissions to the terminal app instead of TouchStrip.

Set `TOUCHSTRIP_TRACE=1` to log every raw report and every recognized gesture to standard error,
with a note on every look at the displays and every change made for the enlarged picture.
This is the thing to attach to a bug report about gestures:

```sh
TOUCHSTRIP_TRACE=1 build/TouchStrip.app/Contents/MacOS/TouchStrip 2> trace.log
```

The trace holds every touch on the strip with its place and time, the places and modes of your
displays, and when the Mac slept, woke up and had its lid closed. It holds no names, paths or
serial numbers. Record only what shows the fault, and read the file before you make it public.

## Tips: using the strip as a widget screen

These are setup suggestions based on Apple's documentation and reports from other users, not features
of TouchStrip.

- Use the strip as an extended display: do not set it to mirror another screen. With Enlarge
  Picture on it mirrors the display TouchStrip made for it, which is meant and best left as it is.
- Add widgets by Control-clicking the wallpaper on the strip and choosing **Edit Widgets**.
- In the Desktop & Dock settings, set **Dim widgets on desktop** to **Never** if you want them in full
  colour.
- Set **Click wallpaper to reveal desktop** to **Only in Stage Manager**, so that a tap on empty
  wallpaper does not push your windows aside.
- Keep the Dock on your main display. It can jump to the strip when the pointer rests at the strip's
  bottom edge.
- macOS may store widget positions per resolution, so decide on **Enlarge Picture** before
  arranging them.

## How it works

The touch controller is a separate USB HID device. TouchStrip seizes it, so macOS stops acting on its
reports, then parses the absolute pointer report, applies calibration, maps the point onto the strip's
current position, recognizes the gesture and posts `CGEvent` mouse and scroll events.

The enlarged picture is a virtual display of 1920 x 540 points at double density that the strip
mirrors, with the panel put back into its own mode.

The lid is read from the power management of macOS, which also tells when it moves.

See [docs/design.md](docs/design.md) for the architecture, [docs/hardware.md](docs/hardware.md) for
what was measured on the panel, and [docs/prior-art.md](docs/prior-art.md) for earlier projects.

## License

[MIT](LICENSE).

Xeneon and Corsair are trademarks of their owner. TouchStrip is an independent project and is not
affiliated with, endorsed by or supported by that company.
