import Foundation
import Testing
@testable import TouchStripKit

@MainActor @Suite struct ClosedLidTests {
    private let world = LidWorld()

    /// The app has run for a while on a MacBook with the lid open: the strip next to the built-in
    /// display, and whatever else is given.
    private func started(usesStrip: Bool = false, with others: [ClosedLid.Display] = []) -> ClosedLid {
        world.displays = [.builtIn] + others + [.strip]
        let closedLid = world.closedLid()
        closedLid.usesStrip = usesStrip
        closedLid.start()
        world.rest()
        return closedLid
    }

    /// The lid is closed: macOS tells, and a moment later the built-in display is gone.
    private func closeTheLid(of closedLid: ClosedLid, leaving displays: [ClosedLid.Display] = [.strip]) {
        world.move(.closed)
        world.run(for: 0.8)
        world.displays = displays
        closedLid.displaysChanged()
    }

    /// The Mac sleeps after the second look and not before: `sleeps` are those so far.
    private func expectSleepOnlyAfterTheSecondLook(_ sleeps: Int, _ location: SourceLocation = #_sourceLocation) {
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 0.1)
        #expect(world.sleeps == sleeps, sourceLocation: location)
        world.run(for: 0.2)
        #expect(world.sleeps == sleeps + 1, sourceLocation: location)
    }

    // MARK: The rule

    @Test func theMacSleepsWhereTheLidIsClosedAndTheStripIsTheOnlyDisplay() {
        #expect(ClosedLid.sleeps(usesStrip: false, isSessionActive: true, lid: .closed, isAsleep: false,
                                 displays: [.strip]))
        #expect(ClosedLid.sleeps(usesStrip: false, isSessionActive: true, lid: .closed, isAsleep: false,
                                 displays: [.enlargedDesktop, .strip]))
    }

    @Test func eachOfTheConditionsIsNeeded() {
        func sleeps(usesStrip: Bool = false, isSessionActive: Bool = true, lid: Lid = .closed,
                    isAsleep: Bool = false, displays: [ClosedLid.Display] = [.strip]) -> Bool {
            ClosedLid.sleeps(usesStrip: usesStrip, isSessionActive: isSessionActive, lid: lid,
                             isAsleep: isAsleep, displays: displays)
        }
        #expect(sleeps())
        #expect(!sleeps(usesStrip: true))
        #expect(!sleeps(isSessionActive: false))
        #expect(!sleeps(lid: .open))
        #expect(!sleeps(lid: .none))
        #expect(!sleeps(isAsleep: true))
        #expect(!sleeps(displays: []))
        #expect(!sleeps(displays: [.enlargedDesktop]))
        #expect(!sleeps(displays: [.strip, .other]))
        #expect(!sleeps(displays: [.strip, .builtIn]))
        #expect(!sleeps(displays: [.other]))
    }

    @Test func aDisplayIsKnownByWhatItReports() {
        typealias Display = ClosedLid.Display
        #expect(Display(vendor: Hardware.displayVendorID, model: Hardware.displayModelID, isBuiltIn: false) == .strip)
        #expect(Display(vendor: Hardware.enlargedDesktopVendorID, model: Hardware.enlargedDesktopProductID,
                        isBuiltIn: false) == .enlargedDesktop)
        // The built-in display of a MacBook, and a display of the same maker on a cable.
        #expect(Display(vendor: 0x610, model: 0xA05C, isBuiltIn: true) == .builtIn)
        #expect(Display(vendor: 0x610, model: 0xAE31, isBuiltIn: false) == .other)
        #expect(Display(vendor: Hardware.displayVendorID, model: 1, isBuiltIn: false) == .other)
        #expect(Display(vendor: Hardware.enlargedDesktopVendorID, model: Hardware.displayModelID,
                        isBuiltIn: false) == .other)
    }

    @Test func theLidIsReadFromWhatItsEntryHolds() {
        #expect(Lid(entry: nil) == .none)
        #expect(Lid(entry: false) == .open)
        #expect(Lid(entry: true) == .closed)
    }

    // MARK: Closing the lid

    @Test func closingTheLidWithOnlyTheStripPutsTheMacToSleep() {
        let closedLid = started()
        #expect(world.sleeps == 0)

        closeTheLid(of: closedLid)
        world.run(for: ClosedLid.settling - 0.1)
        #expect(world.sleeps == 0)
        world.run(for: 0.2)
        #expect(world.sleeps == 1)
    }

    /// The lid alone is a sign: no change of the displays has to follow.
    @Test func theLidThatMovedIsLookedAt() {
        _ = started()
        world.closeTheLid()
        world.settle()
        #expect(world.sleeps == 1)
    }

    @Test func theEnlargedDesktopIsThePictureOfTheStripAndNoOtherDisplay() {
        let closedLid = started()
        closeTheLid(of: closedLid, leaving: [.enlargedDesktop, .strip])
        world.settle()
        #expect(world.sleeps == 1)
    }

    @Test func withAnotherDisplayTheMacStaysAwake() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    /// The lid tells before the built-in display is gone. Whatever the wait, the Mac is not put
    /// to sleep on what the lid alone says.
    @Test func whileTheBuiltInDisplayIsStillThereNothingIsDone() {
        let closedLid = started()
        world.move(.closed)
        world.run(for: 60)
        #expect(world.sleeps == 0)

        world.displays = [.strip]
        closedLid.displaysChanged()
        world.settle()
        #expect(world.sleeps == 1)
    }

    @Test func theChoiceToUseTheStripKeepsTheMacAwake() {
        let closedLid = started(usesStrip: true)
        closeTheLid(of: closedLid)
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func aMacWithoutALidIsNeverPutToSleep() {
        world.lid = .none
        world.displays = [.strip]
        let closedLid = world.closedLid()
        closedLid.start()
        world.rest()
        closedLid.displaysChanged()
        closedLid.didWake()
        world.run(for: 60)
        #expect(!closedLid.hasLid)
        #expect(world.sleeps == 0)
        // And is not even asked about its displays.
        #expect(world.looks == 0)
    }

    @Test func withoutTheStripTheMacIsLeftToMacOS() {
        let closedLid = started()
        closeTheLid(of: closedLid, leaving: [])
        world.run(for: 60)
        world.displays = [.other]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    // MARK: When the strip alone is trusted

    /// Nothing is known of the time before the app ran: another display may be about to come.
    @Test func startedWithTheLidClosedTheMacSleepsAfterTheSecondLook() {
        world.lid = .closed
        world.displays = [.enlargedDesktop, .strip]
        let closedLid = world.closedLid()
        closedLid.start()
        #expect(world.isWatched)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    @Test func aLidClosedSoonAfterTheStartIsNotTrustedYet() {
        let closedLid = world.closedLid()
        closedLid.start()
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 1)
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    @Test func aSignOfAChangeWithTheLidOpenBeginsTheWaitForTrustAnew() {
        let closedLid = world.closedLid()
        closedLid.start()
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 1)
        closedLid.displaysChanged()
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 1)
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// A display that goes dark for a moment as the lid closes is not taken for gone.
    @Test func aDisplayThatWasThereIsWaitedFor() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 1)
        #expect(world.sleeps == 0)

        world.displays = [.other, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func aDisplayThatStaysAwayLeavesTheStripAloneAndTheMacSleeps() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.run(for: 60)

        // Unplugged with the lid closed.
        world.displays = [.strip]
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// A closed MacBook at a desk wakes up: the strip is back at once, the display behind the
    /// dock seconds later.
    @Test func aDisplayThatComesBackLateAfterWakingKeepsTheMacAwake() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.run(for: 60)
        closedLid.willSleep()

        world.displays = [.strip]
        closedLid.didWake()
        world.run(for: 6)
        world.displays = [.other, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    /// Used with the lid open and only the strip, closed, and then plugged into a dock with a
    /// display, still closed. The strip is listed first.
    @Test func aClosedMacBookBroughtToADisplayIsNotPutToSleep() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 1)

        world.isAsleep = false
        closedLid.didWake()
        world.run(for: 6)
        world.displays = [.other, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 1)
    }

    /// The same where nothing tells of the waking but the displays that are back.
    @Test func afterASleepTheStripAloneIsNotTrustedWhateverToldOfTheWaking() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 1)

        world.isAsleep = false
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(1)
    }

    @Test func goingToSleepByOtherMeansEndsTheTrust() {
        let closedLid = started()
        closedLid.willSleep()
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// Opened to wake a MacBook at a desk, and closed again before the display behind the dock
    /// is back.
    @Test func anOpenLidIsNoWordOnTheDisplaysAtOnce() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.run(for: 60)
        closedLid.willSleep()

        world.move(.open)
        world.displays = [.builtIn, .strip]
        closedLid.didWake()
        world.run(for: 5)
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: 5)
        #expect(world.sleeps == 0)
        world.displays = [.other, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    /// Displays that sleep may have dropped one from the list, so what is listed then earns no
    /// trust, however long it stays.
    @Test func whileTheDisplaysSleepTheStripAloneEarnsNoTrust() {
        let closedLid = started(with: [.other])
        world.isAsleep = true
        world.displays = [.builtIn, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)

        world.move(.closed)
        world.displays = [.strip]
        world.isAsleep = false
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    @Test func theLidOpenForAWhileWithoutAnotherDisplayEarnsTheTrust() {
        let closedLid = started(with: [.other])
        // The other display is unplugged while the lid is open.
        world.displays = [.builtIn, .strip]
        closedLid.displaysChanged()
        world.rest()

        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 1)
    }

    /// Where the trust is there, a sign of a change makes one look and no second one.
    @Test func theTrustThatIsThereIsNotAskedForAgain() {
        let closedLid = started()
        var looks = 0
        closedLid.onNote = { _ in looks += 1 }
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(looks == 1)
    }

    /// Without trust to lose, a sign of a change does not even ask about the displays.
    @Test func aSignAsksAboutTheDisplaysOnlyWhereThereIsTrustToLose() {
        let closedLid = world.closedLid()
        closedLid.start()
        world.settle()
        let looksBefore = world.looks
        closedLid.displaysChanged()
        #expect(world.looks == looksBefore)

        world.rest()
        let looksWithTrust = world.looks
        closedLid.displaysChanged()
        #expect(world.looks == looksWithTrust + 1)
    }

    @Test func aDisplaySeenWithTheLidClosedEndsTheTrust() {
        let closedLid = started()
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.settle()
        world.displays = [.strip]
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    @Test func aDisplaySeenWithTheLidOpenEndsTheTrust() {
        let closedLid = started()
        world.displays = [.builtIn, .other, .strip]
        closedLid.displaysChanged()
        world.settle()
        closeTheLid(of: closedLid, leaving: [.strip])
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// A MacBook used away from the desk and then plugged into a dock that has the strip and a
    /// display. The strip is listed first, the lid is closed at once, the display comes seconds
    /// later. What was earned without the strip says nothing about the desk.
    @Test func withoutTheStripNoTrustIsEarned() {
        world.displays = [.builtIn]
        let closedLid = world.closedLid()
        closedLid.start()
        world.run(for: 60)

        world.displays = [.builtIn, .strip]
        closedLid.displaysChanged()
        world.run(for: 1)
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: 5)
        #expect(world.sleeps == 0)
        world.displays = [.other, .strip]
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func aStripThatWasGoneWithTheLidOpenEndsTheTrust() {
        let closedLid = started()
        world.displays = [.builtIn]
        closedLid.displaysChanged()
        world.settle()
        world.displays = [.builtIn, .strip]
        closedLid.displaysChanged()
        world.run(for: 1)
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// What is different for a moment and as before at the look still ends the trust: a strip
    /// that was gone, or a display that was there, may be a dock plugged in anew.
    @Test(arguments: [[ClosedLid.Display.builtIn], [.builtIn, .other, .strip], []])
    func whatTheDisplaysWereForAMomentEndsTheTrust(forAMoment: [ClosedLid.Display]) {
        let closedLid = started()
        world.displays = forAMoment
        closedLid.displaysChanged()
        world.run(for: 1)
        world.displays = [.builtIn, .strip]
        closedLid.displaysChanged()
        world.run(for: 1)
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// A look also finds what no change of the displays told of.
    @Test(arguments: [[ClosedLid.Display.builtIn, .other, .strip], [.builtIn]])
    func aLookThatFindsTheStripNotAloneEndsTheTrust(found: [ClosedLid.Display]) {
        let closedLid = started()
        world.displays = found
        world.move(.open)
        world.settle()
        world.displays = [.builtIn, .strip]
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    @Test func theStripIsAloneWhereItIsThereWithNoOtherDisplay() {
        #expect(ClosedLid.isStripAlone([.builtIn, .strip]))
        #expect(ClosedLid.isStripAlone([.enlargedDesktop, .strip]))
        #expect(ClosedLid.isStripAlone([.strip]))
        #expect(!ClosedLid.isStripAlone([.builtIn]))
        #expect(!ClosedLid.isStripAlone([.builtIn, .other, .strip]))
        #expect(!ClosedLid.isStripAlone([]))
    }

    /// The displays went to sleep and the Mac did not, so nothing told of a sleep. Their waking
    /// ends the trust all the same: the Mac may have been carried to a desk in between.
    @Test func theDisplaysWakingEndsTheTrust() {
        let closedLid = started()
        world.isAsleep = true
        closeTheLid(of: closedLid)
        world.run(for: 60)
        #expect(world.sleeps == 0)

        world.isAsleep = false
        closedLid.didWake()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// The second look with the lid open asks anew as well: what changed without a sign while
    /// it waited earns no trust.
    @Test(arguments: ["the displays sleep", "another display", "no display", "no strip"])
    func theSecondLookWithTheLidOpenEarnsTrustOnlyOnWhatIsThereThen(change: String) {
        let closedLid = world.closedLid()
        closedLid.start()
        world.settle()
        switch change {
        case "the displays sleep": world.isAsleep = true
        case "another display": world.displays = [.builtIn, .other, .strip]
        case "no display": world.displays = []
        default: world.displays = [.builtIn]
        }
        world.run(for: ClosedLid.confirming)

        world.isAsleep = false
        world.displays = [.builtIn, .strip]
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// A closed MacBook without any display, to which the strip is then connected.
    @Test func aClosedLidWithoutTheStripEndsTheTrust() {
        let closedLid = started()
        closeTheLid(of: closedLid, leaving: [.enlargedDesktop])
        world.settle()
        world.displays = [.enlargedDesktop, .strip]
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// No display listed at all is no word on the displays.
    @Test func anEmptyListOfDisplaysEndsTheTrust() {
        let closedLid = started()
        world.displays = []
        closedLid.displaysChanged()
        world.rest()
        world.displays = [.builtIn, .strip]
        closeTheLid(of: closedLid)
        expectSleepOnlyAfterTheSecondLook(0)
    }

    // MARK: The second look

    @Test func aSignOfAChangeEndsTheWaitForTheSecondLook() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: ClosedLid.settling + ClosedLid.confirming - 1)
        // The wait begins anew, although nothing is different.
        closedLid.displaysChanged()
        expectSleepOnlyAfterTheSecondLook(0)
    }

    /// What changed without a sign is seen all the same: the second look asks everything anew.
    @Test(arguments: ["the displays sleep", "the lid is open", "another display is back",
                      "the built-in display is back", "the strip is gone", "the choice"])
    func theSecondLookDecidesOnWhatIsThereThen(change: String) {
        let closedLid = started(usesStrip: true, with: [.other])
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: 60)
        closedLid.usesStrip = false
        world.settle()
        #expect(world.sleeps == 0)

        switch change {
        case "the displays sleep": world.isAsleep = true
        case "the lid is open": world.lid = .open
        case "another display is back": world.displays = [.other, .strip]
        case "the built-in display is back": world.displays = [.builtIn, .strip]
        case "the strip is gone": world.displays = [.enlargedDesktop]
        default:
            // Kept as it is: the Mac sleeps, which shows that the others are what stops it.
            world.run(for: ClosedLid.confirming)
            #expect(world.sleeps == 1)
            return
        }
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func aMacThatRefusesAtTheSecondLookIsNotAskedAgain() {
        let closedLid = started(with: [.other])
        world.takesSleep = false
        closeTheLid(of: closedLid, leaving: [.strip])
        world.run(for: 120)
        #expect(world.sleeps == 1)
    }

    /// The clock of a look that waits stands still while the Mac sleeps, so it could come due
    /// before anything has told of the waking.
    @Test func aLookThatWaitsIsNotTakenOnceTheMacGoesToSleep() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.strip])
        world.settle()
        world.run(for: ClosedLid.confirming - 1)
        closedLid.willSleep()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func aFirstLookThatWaitsIsNotTakenEither() {
        let closedLid = started()
        world.closeTheLid()
        world.run(for: ClosedLid.settling - 0.5)
        closedLid.willSleep()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    // MARK: Signs of a change

    @Test func manySignsOfOneChangeMakeOneLook() {
        let closedLid = started()
        var looks = 0
        closedLid.onNote = { if $0.hasPrefix("lid: closed") { looks += 1 } }
        world.move(.closed)
        world.displays = [.strip]
        for _ in 0..<5 {
            world.run(for: 0.3)
            closedLid.displaysChanged()
        }
        // The last sign was just now: the wait began again with each of them.
        world.run(for: ClosedLid.settling - 0.1)
        #expect(world.sleeps == 0)
        world.run(for: 0.2)
        #expect(world.sleeps == 1)
        #expect(looks == 1)
        world.run(for: 60)
        #expect(world.sleeps == 1)
    }

    @Test func aMacThatRefusesIsNotAskedAgainWithoutASignOfAChange() {
        let closedLid = started()
        world.takesSleep = false
        closeTheLid(of: closedLid)
        world.run(for: 60)
        #expect(world.sleeps == 1)

        // It did not go to sleep, so the strip alone is still what it was.
        closedLid.displaysChanged()
        world.settle()
        #expect(world.sleeps == 2)
    }

    // MARK: Waking

    /// A key wakes a closed MacBook that has a display. It goes back to sleep, after the time
    /// another display would need to come back.
    @Test func wokenWithTheLidStillClosedTheMacSleepsAgain() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 1)
        #expect(world.isAsleep)

        world.isAsleep = false
        closedLid.didWake()
        expectSleepOnlyAfterTheSecondLook(1)
    }

    @Test func wokenByOpeningTheLidTheMacStaysAwake() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 1)

        world.isAsleep = false
        world.move(.open)
        world.displays = [.builtIn, .strip]
        closedLid.didWake()
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 1)

        // And the lid closed again after a while puts it to sleep at once.
        closeTheLid(of: closedLid)
        world.settle()
        #expect(world.sleeps == 2)
    }

    /// What the app hears while the Mac is asleep, or awake only to do work of its own with the
    /// displays dark, sends nothing back to sleep.
    @Test func whileTheDisplaysSleepNothingIsDone() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.isAsleep = true
        world.settle()
        closedLid.displaysChanged()
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    // MARK: The choice of the user

    @Test func untickingTheChoiceWhileTheStripIsTheDisplayPutsTheMacToSleep() {
        let closedLid = started(usesStrip: true)
        closeTheLid(of: closedLid)
        world.run(for: 60)
        #expect(world.sleeps == 0)

        closedLid.usesStrip = false
        world.settle()
        #expect(world.sleeps == 1)
    }

    @Test func tickingTheChoiceInTimeKeepsTheMacAwake() {
        let closedLid = started()
        closeTheLid(of: closedLid)
        world.run(for: ClosedLid.settling - 0.1)
        closedLid.usesStrip = true
        world.run(for: 60)
        #expect(world.sleeps == 0)
    }

    @Test func settingTheChoiceToWhatItIsMakesNoLook() {
        let closedLid = started(with: [.other])
        closeTheLid(of: closedLid, leaving: [.other, .strip])
        world.settle()
        let looksBefore = world.looks
        closedLid.usesStrip = false
        closedLid.isSessionActive = true
        world.run(for: 60)
        #expect(world.looks == looksBefore)
    }

    // MARK: Starting

    @Test func nothingIsDoneBeforeTheStart() {
        world.lid = .closed
        world.displays = [.strip]
        let closedLid = world.closedLid()
        // The choice is taken over first: the Mac is not put to sleep on the choice not yet read.
        closedLid.usesStrip = true
        closedLid.usesStrip = false
        closedLid.displaysChanged()
        closedLid.didWake()
        world.run(for: 60)
        #expect(!world.isWatched)
        #expect(world.sleeps == 0)
        #expect(world.looks == 0)
    }

    @Test func startedTwiceTheLidIsWatchedOnce() {
        var watches = 0
        let closedLid = ClosedLid(system: ClosedLid.System(
            lid: { .open }, isAsleep: { false }, displays: { [] }, watchLid: { _ in watches += 1 },
            sleep: { false }, after: { _, _ in }))
        closedLid.start()
        closedLid.start()
        #expect(watches == 1)
    }

    @Test func onlyAMacWithoutALidHasNone() {
        let closedLid = world.closedLid()
        #expect(closedLid.hasLid)
        world.lid = .closed
        #expect(closedLid.hasLid)
        world.lid = .none
        #expect(!closedLid.hasLid)
    }

    // MARK: Another user

    @Test func whileAnotherUserIsAtTheConsoleTheMacIsTheirs() {
        let closedLid = started()
        closedLid.isSessionActive = false
        closeTheLid(of: closedLid)
        world.run(for: 60)
        #expect(world.sleeps == 0)

        closedLid.isSessionActive = true
        world.settle()
        #expect(world.sleeps == 1)
    }

    // MARK: The trace

    @Test func whatWasFoundAndDoneIsNoted() {
        let closedLid = world.closedLid()
        var notes: [String] = []
        closedLid.onNote = { notes.append($0) }
        closedLid.start()
        world.settle()
        #expect(notes == ["lid: open, displays builtIn + strip"])
        world.run(for: ClosedLid.confirming)
        #expect(notes.last?.hasSuffix(", the strip alone is trusted") == true)

        notes = []
        closeTheLid(of: closedLid, leaving: [.enlargedDesktop, .strip])
        world.settle()
        #expect(notes == ["lid: closed, displays enlargedDesktop + strip", "lid: sleep taken"])

        notes = []
        world.takesSleep = false
        world.isAsleep = false
        closedLid.didWake()
        world.settle()
        #expect(notes.last == "lid: looking again in 15 s")
        world.run(for: ClosedLid.confirming)
        #expect(notes.last == "lid: sleep refused")
    }

    @Test func whatKeepsTheMacAwakeIsNoted() {
        let closedLid = started(usesStrip: true)
        var notes: [String] = []
        closedLid.onNote = { notes.append($0) }
        closedLid.isSessionActive = false
        world.isAsleep = true
        closeTheLid(of: closedLid)
        world.settle()
        #expect(notes.last?.hasSuffix(
            ", asleep, the strip is used as the display, another user is at the console") == true)
    }

    @Test func noDisplayAtAllIsNotedAsNone() {
        #expect(ClosedLid.names(of: []) == "none")
        #expect(ClosedLid.names(of: [.other, .strip]) == "other + strip")
    }

    @Test func aMacWithoutALidIsNotedAsSuch() {
        world.lid = .none
        let closedLid = world.closedLid()
        var notes: [String] = []
        closedLid.onNote = { notes.append($0) }
        closedLid.start()
        world.settle()
        #expect(notes == ["lid: none"])
    }
}
