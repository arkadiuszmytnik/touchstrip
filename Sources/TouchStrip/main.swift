import AppKit

let usage = """
Usage: TouchStrip [testscreen | diagnose | selftest | tap X Y | hold X Y [SECONDS] | swipe X1 Y1 X2 Y2 | brightness [VALUE] | enlarge [SECONDS] | --version | --help]

  (no argument)  run the menu bar app
  testscreen     run the app and open the test screen at once
  diagnose       print device, display, brightness and permission state
  selftest       inject synthetic touches into a test window and check what arrives
  tap X Y        tap the strip without touching it, X and Y from 0 to 1 across and down
  hold X Y       rest a finger there and lift it the same way, which is a right click
  hold X Y S     rest it for S seconds, from 0.5 to 10; from 1.5 the right click comes before the lift
  swipe X1 Y1 X2 Y2  slide across the strip the same way, from the first position to the second
  brightness     print the brightness of the strip
  brightness N   set it to N, a whole number from 0 to 100, and print it
  enlarge        show the enlarged picture for 20 seconds without the app, and report how it went
  enlarge S      show it for S seconds, from 1 to 600
  --version      print the version
  --help         print this help
"""

/// Runs the menu bar app until the user quits it.
@MainActor
func runApp(opensTestScreen: Bool) -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    // `NSApplication.delegate` is weak, so the controller is kept alive for the whole run.
    let controller = AppController(opensTestScreen: opensTestScreen)
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
    exit(EXIT_SUCCESS)
}

func exitWithUsage() -> Never {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(EX_USAGE)
}

let arguments = Array(CommandLine.arguments.dropFirst())
/// What follows the command. Only `tap`, `hold`, `swipe`, `brightness` and `enlarge` take any.
let words = Array(arguments.dropFirst())
switch arguments.first {
case nil:
    MainActor.assumeIsolated { runApp(opensTestScreen: false) }
case "testscreen" where words.isEmpty:
    MainActor.assumeIsolated { runApp(opensTestScreen: true) }
case "diagnose" where words.isEmpty:
    print(Diagnose.report())
case "selftest" where words.isEmpty:
    let passed = MainActor.assumeIsolated { SelfTest().run() }
    exit(passed ? EXIT_SUCCESS : EXIT_FAILURE)
case "tap":
    guard let point = SyntheticTouch.points(from: words, count: 1)?.first else { exitWithUsage() }
    let tapped = MainActor.assumeIsolated { SyntheticTouch.tap(at: point) }
    exit(tapped ? EXIT_SUCCESS : EXIT_FAILURE)
case "hold":
    guard let hold = SyntheticTouch.hold(from: words) else { exitWithUsage() }
    let held = MainActor.assumeIsolated { SyntheticTouch.hold(at: hold.point, for: hold.duration) }
    exit(held ? EXIT_SUCCESS : EXIT_FAILURE)
case "swipe":
    guard let ends = SyntheticTouch.points(from: words, count: 2) else { exitWithUsage() }
    let swiped = MainActor.assumeIsolated { SyntheticTouch.swipe(from: ends[0], to: ends[1]) }
    exit(swiped ? EXIT_SUCCESS : EXIT_FAILURE)
case "brightness":
    guard let request = BrightnessCommand.request(from: words) else { exitWithUsage() }
    exit(BrightnessCommand.run(request) ? EXIT_SUCCESS : EXIT_FAILURE)
case "enlarge":
    guard let seconds = EnlargeCommand.seconds(from: words) else { exitWithUsage() }
    let enlarged = MainActor.assumeIsolated { EnlargeCommand.run(seconds: seconds) }
    exit(enlarged ? EXIT_SUCCESS : EXIT_FAILURE)
case "--version" where words.isEmpty:
    // The version lives in the bundle's Info.plist, which a bare `swift build` product does not have.
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unbundled build")
case "--help" where words.isEmpty:
    print(usage)
default:
    exitWithUsage()
}
