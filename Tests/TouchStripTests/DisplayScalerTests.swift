import CoreGraphics
import Testing
@testable import TouchStripKit

// The order of the changes and the waits between them are those of the trials on the strip. What
// macOS does in return is played by `ScalerWorld`.
@Suite struct DisplayScalerTests {
    private func rig() -> (ScalerWorld, DisplayScaler) {
        let world = ScalerWorld()
        return (world, world.scaler())
    }

    /// Switched on and settled.
    private func running() -> (ScalerWorld, DisplayScaler) {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        world.settle()
        return (world, scaler)
    }

    @Test func nothingIsTouchedUntilItIsWanted() {
        let (world, scaler) = rig()
        scaler.displaysChanged()
        scaler.systemDidWake()
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .off)
        #expect(!scaler.isWanted)
    }

    @Test func switchedOnTheStripMirrorsAnEnlargedDesktopInItsOwnMode() {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        #expect(scaler.state == .changing)
        world.settle()

        #expect(world.log == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
        #expect(world.strip?.mirrored == ScalerWorld.displayID)
        #expect(world.strip?.pixelSize == ScalerWorld.nativeSize)
    }

    @Test func theDisplaysAreLeftToSettleBetweenTheChanges() {
        let (world, scaler) = running()
        #expect(world.times == [0, DisplayScaler.afterCreating, DisplayScaler.afterCreating + DisplayScaler.afterChange])
        #expect(scaler.state == .on)
    }

    /// Every change sets off notifications about the displays. They must not bring the next
    /// change forward.
    @Test func aChangeOfTheDisplaysDoesNotHurryAStep() {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        scaler.displaysChanged()
        scaler.displaysChanged()
        #expect(world.log == ["make 1920 x 540"])
        world.settle()
        #expect(world.log.count == 3)
    }

    @Test func settledItDoesNothingMoreOnAChangeOfTheDisplays() {
        let (world, scaler) = running()
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == 3)
        #expect(scaler.state == .on)
    }

    @Test func switchedOffTheMirroringGoesFirstAndThenTheDisplay() {
        let (world, scaler) = running()
        scaler.setWanted(false)
        #expect(scaler.state == .changing)
        world.settle()

        #expect(world.log.suffix(2) == ["unmirror 5", "gone"])
        #expect(world.times.suffix(2).last! - world.times.suffix(2).first! == DisplayScaler.afterChange)
        #expect(scaler.state == .off)
        #expect(!world.isDisplayThere)
        #expect(world.strip == ScalerWorld.stripAlone)
    }

    /// macOS was seen to put the strip back into its mode by itself. Should it not, it is asked.
    @Test func aStripLeftInTheModeOfTheMirrorIsPutBackOnce() {
        let (world, scaler) = running()
        world.returnsToItsMode = false
        scaler.setWanted(false)
        world.settle()

        #expect(world.log.suffix(3) == ["unmirror 5", "gone", "mode 28 on 5"])
        #expect(world.strip?.pixelSize == ScalerWorld.nativeSize)
        #expect(scaler.state == .off)
    }

    @Test func theStateIsToldOncePerChange() {
        let (world, scaler) = rig()
        var states: [DisplayScaler.State] = []
        scaler.onChange = { states.append($0) }
        scaler.setWanted(true)
        world.settle()
        #expect(states == [.changing, .on])
        scaler.setWanted(false)
        world.settle()
        #expect(states == [.changing, .on, .changing, .off])
    }

    // MARK: What it leaves alone

    @Test func aRotatedStripIsLeftAsItIs() {
        let (world, scaler) = rig()
        world.strip?.isRotated = true
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .leftAlone)
    }

    @Test func aStripThatMirrorsADisplayOfTheUsersChoosingIsLeftAsItIs() {
        let (world, scaler) = rig()
        world.strip?.mirrored = 1
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .leftAlone)
    }

    /// macOS lists other modes for the strip, and is said to start it in 1920 by 1080 at times.
    /// Three quarters of such a mode would be a desktop of another shape, or, for the mode of
    /// 1280 by 360 points on all the pixels, one that makes everything smaller. A panel left in
    /// the mode of the mirror must not be taken for one in its own mode either.
    @Test(arguments: [(1920.0, 1080.0, 1920.0, 1080.0), (1280, 720, 1280, 720), (1280, 360, 2560, 720),
                      (1280, 360, 1280, 360), (1920, 540, 3840, 1080), (3840, 1080, 3840, 1080)])
    func aStripInAnotherModeThanItsOwnIsLeftAsItIs(width: Double, height: Double, pixelsWide: Double,
                                                   pixelsHigh: Double) {
        let (world, scaler) = rig()
        world.strip?.bounds.size = CGSize(width: width, height: height)
        world.strip?.pixelSize = CGSize(width: pixelsWide, height: pixelsHigh)
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .leftAlone)
    }

    @Test func aStripThatIsAsItShouldBeAgainIsEnlarged() {
        let (world, scaler) = rig()
        world.strip?.isRotated = true
        scaler.setWanted(true)
        world.settle()
        world.strip?.isRotated = false
        scaler.displaysChanged()
        world.settle()
        #expect(scaler.state == .on)
    }

    @Test func whereMacOSHasNoWayToDoItNothingIsTried() {
        let (world, scaler) = rig()
        world.isAvailable = false
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .off)
        #expect(!scaler.isAvailable)
    }

    @Test func withoutAStripNothingIsTried() {
        let (world, scaler) = rig()
        world.strip = nil
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)
        #expect(scaler.state == .off)
    }

    // MARK: What can go wrong

    @Test func aDisplayThatMacOSRefusesIsAFailure() {
        let (world, scaler) = rig()
        world.refusesDisplay = true
        scaler.setWanted(true)
        world.settle()
        #expect(scaler.state == .failed)
        #expect(world.log.isEmpty)
    }

    /// The mode could not be asked for again, and the panel would stay in the one of the mirror.
    @Test func withoutTheNumberOfItsModeTheStripIsNotTouched() {
        let (world, scaler) = rig()
        world.knowsTheMode = false
        scaler.setWanted(true)
        world.settle()
        #expect(scaler.state == .failed)
        #expect(world.log.isEmpty)
    }

    @Test func aDisplayThatNeverComesOnlineIsRemovedAgain() {
        let (world, scaler) = rig()
        world.displayComesOnline = false
        scaler.setWanted(true)
        world.settle()

        #expect(world.log == ["make 1920 x 540", "gone"])
        #expect(world.times[1] == DisplayScaler.afterCreating
            + Double(DisplayScaler.checksForDisplay - 1) * DisplayScaler.betweenChecks)
        #expect(scaler.state == .failed)
    }

    @Test func whatMacOSKeepsUndoingIsGivenUpAndTheStripLeftAlone() {
        let (world, scaler) = rig()
        world.keepsTheMirror = false
        scaler.setWanted(true)
        world.settle()

        #expect(world.log.filter { $0.hasPrefix("mirror") }.count == DisplayScaler.changes)
        #expect(world.log.last == "gone")
        #expect(scaler.state == .failed)
        #expect(world.strip == ScalerWorld.stripAlone)

        let changes = world.log.count
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == changes)
        #expect(scaler.state == .failed)
    }

    private func failed() -> (ScalerWorld, DisplayScaler) {
        let (world, scaler) = rig()
        world.keepsTheMirror = false
        scaler.setWanted(true)
        world.settle()
        world.keepsTheMirror = true
        return (world, scaler)
    }

    @Test func afterAFailureSwitchingItOnAgainTriesAgain() {
        let (world, scaler) = failed()
        scaler.setWanted(true)
        world.settle()
        #expect(scaler.state == .on)
    }

    @Test func afterAFailureWakingUpTriesAgain() {
        let (world, scaler) = failed()
        scaler.systemDidWake()
        world.settle()
        #expect(scaler.state == .on)
    }

    @Test func afterAFailurePluggingTheStripInAgainTriesAgain() {
        let (world, scaler) = failed()
        world.strip = nil
        scaler.displaysChanged()
        world.settle()
        #expect(scaler.state == .failed)
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(scaler.state == .on)
    }

    // MARK: What macOS changes behind it

    @Test func aMirroringThatMacOSDroppedIsMadeAgain() {
        let (world, scaler) = running()
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.suffix(2) == ["mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(world.displaysMade == 1)
        #expect(scaler.state == .on)
    }

    /// Mirroring changes the mode, so asking for the mode first would have to be done twice.
    @Test func withMirroringAndModeBothGoneTheMirroringComesFirst() {
        let (world, scaler) = running()
        let before = world.log.count
        world.strip = ScalerWorld.stripAlone
        world.strip?.pixelSize = CGSize(width: 1920, height: 540)
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    @Test func aModeThatMacOSChangedIsAskedForAgain() {
        let (world, scaler) = running()
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.systemDidWake()
        world.settle()
        #expect(world.log.suffix(2) == ["mode 28 on 5", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// Dropped after every sleep, say, for weeks: that is no fight, and it is repaired each time.
    @Test func whatIsUndoneOnceInAWhileIsRepairedEveryTime() {
        let (world, scaler) = running()
        for _ in 0..<(DisplayScaler.changes * 3) {
            world.pass(DisplayScaler.calm + 1)
            world.strip = ScalerWorld.stripAlone
            scaler.displaysChanged()
            world.settle()
            #expect(scaler.state == .on)
        }
    }

    @Test func unpluggingTheStripRemovesTheDisplayAndPluggingItInBringsItBack() {
        let (world, scaler) = running()
        world.strip = nil
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.last == "gone")
        #expect(!world.log.contains("unmirror 5"))
        #expect(scaler.state == .off)

        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(world.displaysMade == 2)
        #expect(scaler.state == .on)
    }

    /// Chosen under System Settings while the enlarged desktop was on. That choice is not undone.
    @Test func aStripTheUserHasMirrorAnotherDisplayIsGivenUpTo() {
        let (world, scaler) = running()
        world.strip?.mirrored = 1
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.last == "gone")
        #expect(!world.log.contains("unmirror 5"))
        #expect(world.strip?.mirrored == 1)
        #expect(scaler.state == .leftAlone)
    }

    @Test func aStripThatIsRotatedIsLetGo() {
        let (world, scaler) = running()
        world.strip?.isRotated = true
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.suffix(2) == ["unmirror 5", "gone"])
        #expect(scaler.state == .leftAlone)
    }

    /// Its mode is whatever macOS gives a rotated panel, and the number from before is not for it.
    @Test func aStripThatWasRotatedIsNotAskedForItsOldMode() {
        let (world, scaler) = running()
        world.returnsToItsMode = false
        world.strip?.isRotated = true
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.suffix(2) == ["unmirror 5", "gone"])
    }

    // MARK: While the displays sleep

    /// As it was seen when the displays went dark: the strip reports no mirroring, and has it
    /// again when they wake.
    @Test func whileTheDisplaysSleepNothingIsChanged() {
        let (world, scaler) = running()
        let before = world.log.count
        let looks = world.looks
        world.isAsleep = true
        world.strip?.mirrored = kCGNullDirectDisplay
        for _ in 0..<20 {
            scaler.displaysChanged()
            world.settle()
            world.pass(30)
        }
        #expect(world.log.count == before)
        #expect(world.looks == looks)
        #expect(world.isDisplayThere)
        #expect(scaler.state == .on)

        world.isAsleep = false
        world.strip?.mirrored = ScalerWorld.displayID
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)
    }

    @Test func aMirroringStillGoneWhenTheDisplaysWakeIsMadeAgain() {
        let (world, scaler) = running()
        let before = world.log.count
        world.isAsleep = true
        world.strip?.mirrored = kCGNullDirectDisplay
        scaler.displaysChanged()
        world.settle()

        world.isAsleep = false
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// A look that was scheduled before the displays went dark finds them asleep and does
    /// nothing. Switching on goes on where it was when they wake.
    @Test func switchingOnGoesOnWhenTheDisplaysWake() {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        world.isAsleep = true
        world.settle()
        #expect(world.log == ["make 1920 x 540"])
        #expect(scaler.state == .changing)

        world.isAsleep = false
        scaler.displaysChanged()
        world.settle()
        #expect(world.log == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    @Test func nothingIsStartedWhileTheDisplaysSleep() {
        let (world, scaler) = rig()
        world.isAsleep = true
        scaler.setWanted(true)
        world.settle()
        #expect(world.log.isEmpty)

        world.isAsleep = false
        scaler.displaysChanged()
        world.settle()
        #expect(scaler.state == .on)
    }

    /// macOS was not seen to tell of a change when the displays went dark or came back. That they
    /// woke up is what brings the next look, a little later, as after the Mac woke up.
    @Test func wakingDisplaysAreLookedAtALittleLater() {
        let (world, scaler) = running()
        world.isAsleep = true
        world.strip?.mirrored = kCGNullDirectDisplay
        world.pass(600)
        world.isAsleep = false
        let looks = world.looks
        let before = world.log.count
        scaler.displaysDidWake()
        #expect(world.looks == looks)
        world.run(for: DisplayScaler.afterWaking - 0.1)
        #expect(world.looks == looks)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// A look that was scheduled before the sleep would come too soon after it, while the displays
    /// are still coming back. Waking puts it off.
    @Test func aLookThatWasDueIsPutOffByWakingDisplays() {
        let (world, scaler) = running()
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        #expect(world.log.last == "move 21 to -1920, 442")
        world.pass(1.2)
        let looks = world.looks
        scaler.displaysDidWake()
        world.run(for: DisplayScaler.afterWaking - 0.1)
        #expect(world.looks == looks)
        world.settle()
        #expect(world.looks == looks + 1)
        #expect(scaler.state == .on)
    }

    @Test func aLookThatWasDueIsPutOffByTheMacWaking() {
        let (world, scaler) = running()
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.pass(1.2)
        let looks = world.looks
        scaler.systemDidWake()
        world.run(for: DisplayScaler.afterWaking - 0.1)
        #expect(world.looks == looks)
        world.settle()
        #expect(world.looks == looks + 1)
        #expect(scaler.state == .on)
    }

    /// The Mac and its displays each tell of waking, in either order. It is looked at once, a
    /// little after the later of the two.
    @Test func theMacAndItsDisplaysWakingAreLookedAtOnce() {
        let (world, scaler) = running()
        let looks = world.looks
        scaler.systemDidWake()
        world.run(for: 1)
        scaler.displaysDidWake()
        world.run(for: DisplayScaler.afterWaking - 0.1)
        #expect(world.looks == looks)
        world.settle()
        #expect(world.looks == looks + 1)
        #expect(scaler.state == .on)
    }

    /// Unlike the Mac waking up, it is no new start for a picture that was given up.
    @Test func wakingDisplaysDoNotTryAgainWhatWasGivenUp() {
        let (world, scaler) = rig()
        world.keepsTheMirror = false
        scaler.setWanted(true)
        world.settle()
        #expect(scaler.state == .failed)
        let before = world.log.count
        scaler.displaysDidWake()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .failed)
    }

    @Test func shuttingDownWorksWhileTheDisplaysSleep() {
        let (world, scaler) = running()
        world.isAsleep = true
        scaler.shutDown()
        #expect(!world.isDisplayThere)
        #expect(scaler.state == .off)
    }

    // MARK: A mode that macOS does not tell

    /// As it was seen after the displays woke up: no size told for the mode of the strip, which
    /// was in its own all the while, and its number told as before.
    @Test func aModeWithoutASizeIsKnownByItsNumber() {
        let (world, scaler) = running()
        let before = world.log.count
        var states: [DisplayScaler.State] = []
        scaler.onChange = { states.append($0) }
        world.tellsTheSize = false
        let looks = world.looks
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(world.looks == looks + 1)
        #expect(states.isEmpty)
        #expect(scaler.state == .on)
    }

    @Test func aModeWithoutASizeThatHasAnotherNumberIsAskedForAgain() {
        let (world, scaler) = running()
        let before = world.log.count
        world.tellsTheSize = false
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// The size decides where it is told: the number is not asked about.
    @Test func aSizeThatIsToldDecidesWhateverTheNumber() {
        let (world, scaler) = running()
        let before = world.log.count
        world.knowsTheMode = false
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mode 28 on 5"])
    }

    @Test func aSizeThatIsToldDecidesAgainstANumberThatSaysOtherwise() {
        let (world, scaler) = running()
        let before = world.log.count
        world.staleMode = ScalerWorld.mirroredMode
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        world.staleMode = ScalerWorld.nativeMode
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.displaysChanged()
        world.run(for: 1)
        #expect(Array(world.log.dropFirst(before)) == ["mode 28 on 5"])
    }

    /// The looks that ran out on one display say nothing about the next.
    @Test func aNewDisplayGetsANewCountOfLooksAtItsMode() {
        let (world, scaler) = running()
        tellingNothing(world)
        scaler.displaysChanged()
        world.settle()
        world.strip = nil
        scaler.displaysChanged()
        world.settle()
        #expect(!world.isDisplayThere)

        world.knowsTheMode = true
        world.tellsTheSize = true
        world.whenMirrored = { self.tellingNothing(world) }
        world.pass(DisplayScaler.calm + 1)
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.run(for: 6)
        #expect(scaler.state == .changing)
        world.settle()
        #expect(scaler.state == .on)
    }

    private func tellingNothing(_ world: ScalerWorld) {
        world.tellsTheSize = false
        world.knowsTheMode = false
    }

    /// Neither told: nothing is known to be wrong, so nothing is changed.
    @Test func aModeThatIsNotToldIsNoReasonForAChange() {
        let (world, scaler) = running()
        let before = world.log.count
        var states: [DisplayScaler.State] = []
        scaler.onChange = { states.append($0) }
        tellingNothing(world)
        scaler.displaysChanged()
        world.run(for: 6)
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        world.tellsTheSize = true
        world.settle()
        #expect(world.log.count == before)
        #expect(states.isEmpty)
        #expect(scaler.state == .on)
    }

    @Test func aModeToldLaterAndFoundChangedIsAskedForAgain() {
        let (world, scaler) = running()
        let before = world.log.count
        tellingNothing(world)
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.displaysChanged()
        world.run(for: 4)
        #expect(world.log.count == before)

        world.tellsTheSize = true
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// It is looked at a few times, a change apart, and then taken as it is. Nothing fails.
    @Test func aModeThatIsNeverToldIsLookedAtAFewTimesOnly() {
        let (world, scaler) = running()
        let before = world.log.count
        tellingNothing(world)
        scaler.displaysChanged()
        let looks = world.looks
        let start = world.time
        world.settle()
        #expect(world.looks == looks + DisplayScaler.reads)
        #expect(world.time - start == Double(DisplayScaler.reads) * DisplayScaler.afterChange)
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        // A later look does not start the count again while there is still no mode told.
        let later = world.looks
        scaler.displaysChanged()
        world.settle()
        #expect(world.looks == later + 1)
        #expect(scaler.state == .on)
    }

    @Test func aModeToldAgainGivesANewCountOfLooks() {
        let (world, scaler) = running()
        tellingNothing(world)
        scaler.displaysChanged()
        world.settle()
        world.knowsTheMode = true
        scaler.displaysChanged()
        world.settle()

        world.knowsTheMode = false
        scaler.displaysChanged()
        let looks = world.looks
        world.settle()
        #expect(world.looks == looks + DisplayScaler.reads)
    }

    /// A mirroring made again puts the panel into another mode. The looks that ran out before
    /// are counted anew, so that this mode is waited for and asked back.
    @Test func aMirroringMadeAgainGivesANewCountOfLooksAtTheMode() {
        let (world, scaler) = running()
        tellingNothing(world)
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.strip?.mirrored = kCGNullDirectDisplay
        scaler.displaysChanged()
        world.run(for: 5)
        #expect(Array(world.log.dropFirst(before)) == ["mirror 5 onto 21 at -1920, 442"])
        world.knowsTheMode = true
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(world.showsTheEnlargedDesktop)
        #expect(scaler.state == .on)
    }

    /// So are they after a mode that was told and asked back.
    @Test func aModeAskedBackGivesANewCountOfLooks() {
        let (world, scaler) = running()
        tellingNothing(world)
        scaler.displaysChanged()
        world.settle()

        world.tellsTheSize = true
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        scaler.displaysChanged()
        #expect(world.log.last == "mode 28 on 5")
        tellingNothing(world)
        let looks = world.looks
        world.settle()
        // Ten looks that find no mode told, and the one that takes it as it is.
        #expect(world.looks == looks + DisplayScaler.reads + 1)
        #expect(scaler.state == .on)
    }

    /// Switched off while no size is told: the strip is in its own mode by its number, and is not
    /// asked for it again.
    @Test func switchedOffWithoutASizeToldTheModeIsNotAskedForAgain() {
        let (world, scaler) = running()
        let before = world.log.count
        world.tellsTheSize = false
        scaler.setWanted(false)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["unmirror 5", "gone"])
        #expect(scaler.state == .off)
    }

    /// A mode of which nothing is told is not known to be wrong, so it is left.
    @Test func switchedOffWithNoModeToldNothingIsAskedFor() {
        let (world, scaler) = running()
        let before = world.log.count
        tellingNothing(world)
        world.returnsToItsMode = false
        scaler.setWanted(false)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["unmirror 5", "gone"])
        #expect(scaler.state == .off)
    }

    @Test func switchedOffWithoutASizeToldAModeLeftBehindIsAskedBackByItsNumber() {
        let (world, scaler) = running()
        let before = world.log.count
        world.tellsTheSize = false
        world.returnsToItsMode = false
        scaler.setWanted(false)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["unmirror 5", "gone", "mode 28 on 5"])
        #expect(scaler.state == .off)
    }

    /// Also while it is being switched on: the mode is asked for once it is told, not before.
    @Test func switchingOnWaitsForAModeThatIsNotToldYet() {
        let (world, scaler) = rig()
        world.whenMirrored = { self.tellingNothing(world) }
        scaler.setWanted(true)
        world.run(for: 5)
        #expect(world.log == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442"])
        #expect(scaler.state == .changing)

        world.knowsTheMode = true
        world.settle()
        #expect(world.log == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    /// The place does not wait for the mode to be told.
    @Test func aDesktopElsewhereIsPutBackWhileNoModeIsTold() {
        let (world, scaler) = running()
        let before = world.log.count
        tellingNothing(world)
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
        #expect(world.displayPlace == CGPoint(x: -1920, y: 442))

        let looks = world.looks
        world.settle()
        #expect(world.log.count == before + 1)
        #expect(world.looks == looks + DisplayScaler.reads)
        #expect(scaler.state == .on)
    }

    // MARK: Where the enlarged desktop is

    private static let itsPlace = CGPoint(x: -1920, y: 442)
    private static let below = CGPoint(x: 0, y: 982)

    private func moves(_ world: ScalerWorld, from index: Int = 0) -> [String] {
        world.log.dropFirst(index).filter { $0.hasPrefix("move") }
    }

    /// As it was found after a sleep: the mirroring still there, the panel in the mode of the
    /// mirror, and the display beside the main display, where macOS puts a new one.
    @Test func afterWakingADesktopThatMacOSMovedIsPutBack() {
        let (world, scaler) = running()
        let before = world.log.count
        world.strip?.pixelSize = ScalerWorld.mirroredSize
        world.displayPlace = ScalerWorld.newPlace
        scaler.systemDidWake()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["mode 28 on 5", "move 21 to -1920, 442"])
        #expect(world.displayPlace == Self.itsPlace)
        #expect(scaler.state == .on)
    }

    /// It does not take the news of waking: whenever the displays are looked at, a desktop that
    /// is elsewhere is put back. So the order in which macOS tells of things does not matter.
    @Test func aDesktopFoundElsewhereIsPutBackAtAnyLook() {
        let (world, scaler) = running()
        world.pass(3600)
        let before = world.log.count
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        #expect(scaler.state == .changing)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
        #expect(world.displayPlace == Self.itsPlace)
        #expect(scaler.state == .on)
    }

    /// Between other displays macOS may not have it at the very point it is asked for, and a
    /// user may insist. It is asked a few times, a change apart, and then left where it is.
    @Test func aDesktopThatKeepsComingBackToAnotherPlaceIsLeftThere() {
        let (world, scaler) = running()
        let before = world.log.count
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == Array(repeating: "move 21 to -1920, 442", count: DisplayScaler.moves))
        let times = world.times.suffix(DisplayScaler.moves)
        #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 == DisplayScaler.afterChange })
        #expect(scaler.state == .on)

        // Also when the count has started again: that place is the one it is left at.
        world.pass(DisplayScaler.calm + 1)
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before + DisplayScaler.moves)
        #expect(scaler.state == .on)
    }

    @Test func wakingUpTriesThePlaceAgain() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.movesTheDisplay = true
        scaler.systemDidWake()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
        #expect(world.displayPlace == Self.itsPlace)
    }

    @Test func aMirroringMadeAgainTriesThePlaceAgain() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.pass(DisplayScaler.calm + 1)
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(moves(world, from: before).count == DisplayScaler.moves)
    }

    /// Moved by hand under System Settings again and again: put back a few times, then left.
    /// Putting it back takes nothing from the changes the picture itself may need, and a place is
    /// never what it fails over.
    @Test func aDesktopMovedAgainAndAgainIsLeftAfterAFewTimesAndNothingFails() {
        let (world, scaler) = running()
        let before = world.log.count
        for _ in 0..<(DisplayScaler.moves + 2) {
            world.displayPlace = Self.below
            scaler.displaysChanged()
            world.settle()
            #expect(scaler.state == .on)
        }
        #expect(moves(world, from: before).count == DisplayScaler.moves)
        #expect(world.displayPlace == Self.below)

        // The picture has all of its own changes left: what macOS undoes now is still repaired.
        for _ in 0..<(DisplayScaler.changes - 2) {
            world.strip?.pixelSize = ScalerWorld.mirroredSize
            scaler.displaysChanged()
            world.settle()
            #expect(world.log.last == "mode 28 on 5")
            #expect(scaler.state == .on)
        }
    }

    @Test func aWhileLaterADesktopMovedSomewhereElseIsPutBackAgain() {
        let (world, scaler) = running()
        for _ in 0...DisplayScaler.moves {
            world.displayPlace = Self.below
            scaler.displaysChanged()
            world.settle()
        }
        let before = world.log.count
        world.pass(DisplayScaler.calm + 1)
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
    }

    /// Put back and found in its place, it is watched again: the place it was left at before
    /// is no longer one to leave it at.
    @Test func aPlaceItWasLeftAtIsForgottenOnceItIsBackInItsOwn() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        world.movesTheDisplay = true
        world.displayPlace = Self.itsPlace
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.pass(DisplayScaler.calm + 1)
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
    }

    /// The place was worked out against the main display of the start. Against another one it
    /// says nothing, and the desktop is left where macOS has it.
    @Test func withAnotherMainDisplayTheDesktopIsLeftWhereItIs() {
        let (world, scaler) = running()
        let before = world.log.count
        world.main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        world.displayPlace = CGPoint(x: 1920, y: 0)
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        // With the main display of the start back, it has its place again.
        world.main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
    }

    /// With the lid closed the enlarged desktop is the main display itself, at the origin of all
    /// displays, where nothing can move it from.
    @Test func asTheMainDisplayItselfTheDesktopIsLeftWhereItIs() {
        let (world, scaler) = running()
        let before = world.log.count
        world.main = CGRect(x: 0, y: 0, width: 1920, height: 540)
        world.displayPlace = .zero
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)

        // The lid is opened again, and macOS puts it where a new display goes.
        world.main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
        #expect(world.displayPlace == Self.itsPlace)
    }

    @Test func aMirroringMadeAgainWithAnotherMainDisplayLeavesTheDesktopWhereItIs() {
        let (world, scaler) = running()
        world.main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        world.displayPlace = CGPoint(x: 1920, y: 0)
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.suffix(2) == ["mirror 5 onto 21 at 1920, 0", "mode 28 on 5"])
        #expect(scaler.state == .on)
    }

    @Test func atTheStartAPlaceThatMacOSWillNotHaveIsAskedForAFewTimesAndThenLeft() {
        let (world, scaler) = rig()
        world.movesTheDisplay = false
        scaler.setWanted(true)
        world.settle()
        #expect(world.log == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442", "mode 28 on 5"]
            + Array(repeating: "move 21 to -1920, 442", count: DisplayScaler.moves))
        #expect(scaler.state == .on)
    }

    /// What one display was left at says nothing about the next one.
    @Test func aNewDisplayIsPutInItsPlaceWhateverHappenedToTheLastOne() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        world.strip = nil
        scaler.displaysChanged()
        world.settle()
        #expect(!world.isDisplayThere)

        let before = world.log.count
        world.pass(DisplayScaler.calm + 1)
        world.strip = ScalerWorld.stripAlone
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["make 1920 x 540", "mirror 5 onto 21 at -1920, 442", "mode 28 on 5"]
            + Array(repeating: "move 21 to -1920, 442", count: DisplayScaler.moves))
        #expect(scaler.state == .on)
    }

    /// macOS may have the strip mirror the new display by itself, before it is looked at. The
    /// place the last display was left at is then forgotten all the same.
    @Test func aNewDisplayThatMacOSHasMirroredAlreadyIsPutInItsPlaceToo() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        world.strip = nil
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.pass(DisplayScaler.calm + 1)
        world.strip = ScalerWorld.stripAlone
        world.whenMade = {
            world.strip?.mirrored = ScalerWorld.displayID
            world.movesTheDisplay = true
        }
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["make 1920 x 540", "move 21 to -1920, 442"])
        #expect(world.displayPlace == Self.itsPlace)
        #expect(scaler.state == .on)
    }

    /// The strip arranged against a second monitor: after waking that monitor may not be back
    /// yet, and macOS will not have the desktop at a place with nothing beside it. Once the
    /// monitor is connected again, the place is asked for again.
    @Test func aPlaceRefusedWhileADisplayWasMissingIsAskedForAgainOnceItIsBack() {
        let (world, scaler) = running()
        world.others = [1, 2]
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        world.others = [1]
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.systemDidWake()
        world.settle()
        #expect(moves(world, from: before).count == DisplayScaler.moves)
        #expect(scaler.state == .on)

        world.others = [1, 2]
        world.movesTheDisplay = true
        scaler.displaysChanged()
        world.settle()
        #expect(moves(world, from: before).count == DisplayScaler.moves + 1)
        #expect(world.displayPlace == Self.itsPlace)
        #expect(scaler.state == .on)
    }

    /// With the same displays connected, a place it was left at stays one to leave it at.
    @Test func amongTheSameDisplaysAPlaceItWasLeftAtIsNotAskedAbout() {
        let (world, scaler) = running()
        let before = world.log.count
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()
        world.movesTheDisplay = true
        for _ in 0..<5 {
            world.pass(DisplayScaler.calm + 1)
            scaler.displaysChanged()
            world.settle()
        }
        #expect(moves(world, from: before).count == DisplayScaler.moves)
        #expect(world.displayPlace == ScalerWorld.newPlace)
    }

    /// Other displays connected are no reason by themselves to move anything.
    @Test func aDisplayPluggedInLeavesADesktopInItsPlaceAlone() {
        let (world, scaler) = running()
        let before = world.log.count
        world.others = [1, 2]
        scaler.displaysChanged()
        world.settle()
        world.others = [1]
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == before)
        #expect(scaler.state == .on)
    }

    @Test func switchingItOnGivesANewCountOfMoves() {
        let (world, scaler) = running()
        world.movesTheDisplay = false
        world.displayPlace = ScalerWorld.newPlace
        scaler.displaysChanged()
        world.settle()

        let before = world.log.count
        scaler.setWanted(true)
        world.movesTheDisplay = true
        world.displayPlace = Self.below
        scaler.displaysChanged()
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["move 21 to -1920, 442"])
    }

    // MARK: Chains that must end

    /// A panel that goes offline for a while whenever its mode changes, as one behind a hub may:
    /// gone at the look after the mirroring, back once the display made for it has been removed.
    @Test func aStripThatDropsOutWheneverItIsMirroredIsGivenUp() {
        let (world, scaler) = rig()
        world.whenMirrored = { world.strip = nil }
        world.whenGone = { world.strip = ScalerWorld.stripAlone }
        scaler.setWanted(true)
        world.settle()
        #expect(world.displaysMade == DisplayScaler.displays)
        #expect(!world.isDisplayThere)
        #expect(scaler.state == .failed)
    }

    /// Should macOS remember the user's mirroring for the set of displays that has the enlarged
    /// desktop in it: free when that desktop is gone, mirroring again as soon as it is back.
    @Test func aChoiceOfTheUsersThatReturnsWithEveryDisplayIsGivenUp() {
        let (world, scaler) = running()
        world.whenMade = { world.strip?.mirrored = 1 }
        world.whenGone = { world.strip = ScalerWorld.stripAlone }
        world.strip?.mirrored = 1
        scaler.displaysChanged()
        world.settle()
        #expect(world.displaysMade == DisplayScaler.displays)
        #expect(!world.isDisplayThere)
        #expect(scaler.state == .failed)
    }

    @Test func aCableThatIsPulledAgainAndAgainGetsNoDisplayAfterTheThird() {
        let (world, scaler) = running()
        func replug() {
            world.strip = nil
            scaler.displaysChanged()
            world.settle()
            world.strip = ScalerWorld.stripAlone
            scaler.displaysChanged()
            world.settle()
        }
        for _ in 1..<DisplayScaler.displays {
            replug()
            #expect(scaler.state == .on)
        }
        replug()
        #expect(scaler.state == .failed)
        #expect(world.displaysMade == DisplayScaler.displays)

        // A minute later the count starts again.
        world.pass(DisplayScaler.calm + 1)
        replug()
        #expect(scaler.state == .on)
    }

    @Test func switchingItOnGivesANewCountOfDisplays() {
        let (world, scaler) = running()
        for _ in 0..<(DisplayScaler.displays * 2) {
            scaler.setWanted(false)
            world.settle()
            scaler.setWanted(true)
            world.settle()
            #expect(scaler.state == .on)
        }
    }

    // MARK: Leaving

    @Test func shuttingDownGivesTheStripItsDesktopBackWithoutWaiting() {
        let (world, scaler) = running()
        scaler.shutDown()
        #expect(world.log.suffix(2) == ["unmirror 5", "gone"])
        #expect(world.times.suffix(2).first == world.times.last)
        #expect(scaler.state == .off)

        let changes = world.log.count
        world.settle()
        scaler.displaysChanged()
        world.settle()
        #expect(world.log.count == changes)
    }

    @Test func shuttingDownInTheMiddleOfSwitchingOnLeavesNothingBehind() {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        scaler.shutDown()
        let looks = world.looks
        world.settle()
        #expect(world.log == ["make 1920 x 540", "gone"])
        #expect(scaler.state == .off)
        // The look that was scheduled does not come any more.
        #expect(world.looks == looks)
    }

    /// Switched on again while it was on its way out, the display is kept. The next time it is
    /// switched off, the mirroring has to go first again.
    @Test func switchedOnAgainOnItsWayOutItStillUnmirrorsTheNextTime() {
        let (world, scaler) = running()
        scaler.setWanted(false)
        scaler.setWanted(true)
        world.settle()
        #expect(world.displaysMade == 1)
        #expect(scaler.state == .on)

        let before = world.log.count
        scaler.setWanted(false)
        world.settle()
        #expect(Array(world.log.dropFirst(before)) == ["unmirror 5", "gone"])
        #expect(scaler.state == .off)
    }

    @Test func switchedOffInTheMiddleOfSwitchingOnItIsUndone() {
        let (world, scaler) = rig()
        scaler.setWanted(true)
        scaler.setWanted(false)
        world.settle()
        #expect(world.log == ["make 1920 x 540", "gone"])
        #expect(scaler.state == .off)
    }

    @Test func aScalerThatIsGoneTakesItsDisplayAlong() {
        let world = ScalerWorld()
        var scaler: DisplayScaler? = world.scaler()
        scaler?.setWanted(true)
        world.settle()
        scaler = nil
        #expect(!world.isDisplayThere)
    }
}
