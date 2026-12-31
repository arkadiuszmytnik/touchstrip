import AppKit
import IOKit
import ServiceManagement
import TouchStripKit

/// How the touch controller stands, as the menu words it.
enum ControllerStatus: Equatable {
    case connected, notFound
    /// Let go of because the user switched touch off.
    case disabled
    case needsAccessibility, needsInputMonitoring
    case cannotOpen(code: UInt32)

    var text: String {
        switch self {
        case .connected: return Text.connected.localized
        case .notFound: return Text.notFound.localized
        case .disabled: return Text.releasedDisabled.localized
        case .needsAccessibility: return Text.releasedNeedsAccessibility.localized
        case .needsInputMonitoring: return Text.needsInputMonitoring.localized
        case .cannotOpen(let code): return Text.cannotOpen.localized(code)
        }
    }
}

/// The menu bar item. The menu is rebuilt each time it opens, so it always shows the current state.
/// The brightness row alone is kept, so that it can show the last reading until the new one arrives.
///
/// What is used every day is on top. What is set up once is under Settings, and the state of the
/// controller, the display and the permissions is under Diagnostics, out of the way for as long as
/// all is well. Whatever needs the user comes first in the menu instead, see `attention`.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private unowned let controller: AppController
    /// As wide as the icon needs: a square item would cut off both ends of the strip in it.
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private let brightnessRow: BrightnessRow

    init(controller: AppController) {
        self.controller = controller
        brightnessRow = BrightnessRow(worker: controller.brightness)
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        updateIcon()
    }

    private let icon = MenuBarIcon.make()

    /// Dims the icon while touch is not being handled, which is whenever the controller is not ours.
    func updateIcon() {
        item.button?.image = icon
        item.button?.appearsDisabled = controller.deviceState != .seized
    }

    func forgetBrightness() {
        brightnessRow.forget()
    }

    /// The display is asked here and not while the menu is rebuilt, which AppKit also does without
    /// opening it.
    func menuWillOpen(_ menu: NSMenu) {
        brightnessRow.refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        controller.refreshPermissions()
        menu.removeAllItems()
        menu.userInterfaceLayoutDirection = .ofTexts

        let status = Self.controllerStatus(isEnabled: controller.isEnabled, accessibility: controller.accessibility,
                                           inputMonitoring: controller.inputMonitoring,
                                           device: controller.deviceState)
        let attention = Self.attention(controller: status, hasDisplay: controller.display != nil,
                                       accessibility: controller.accessibility,
                                       inputMonitoring: controller.inputMonitoring)
        attention.map(item(for:)).forEach(menu.addItem)
        if !attention.isEmpty { menu.addItem(.separator()) }
        brightnessRow.updateLanguage()
        brightnessRow.items.forEach(menu.addItem)
        if let enlarge = enlargeItem() {
            // With the brightness, above the line that ends what is about the picture.
            menu.insertItem(enlarge, at: menu.numberOfItems - 1)
        }

        menu.addItem(ActionItem(Text.enabled.localized, isOn: controller.isEnabled) { [controller] in
            controller.setEnabled(!controller.isEnabled)
        })
        menu.addItem(ActionItem(Text.restoreCursor.localized, isOn: controller.restoresCursor) { [controller] in
            controller.setRestoresCursor(!controller.restoresCursor)
        })
        if controller.canHideCursor {
            menu.addItem(ActionItem(Text.hideCursor.localized, isOn: controller.hidesCursor) { [controller] in
                controller.setHidesCursor(!controller.hidesCursor)
            })
        }
        menu.addItem(.separator())
        menu.addItem(settingsItem())
        menu.addItem(diagnosticsItem(status))
        menu.addItem(.separator())
        let quit = ActionItem(Text.quit.localized) { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    /// Nil where this macOS cannot do it. A dash stands for wanted and not there: it failed, or
    /// the strip is one that is left as it is.
    private func enlargeItem() -> NSMenuItem? {
        guard controller.canEnlargePicture else { return nil }
        let item = ActionItem(Text.enlargePicture.localized, isOn: controller.enlargesPicture) { [controller] in
            controller.setEnlargesPicture(!controller.enlargesPicture)
        }
        item.state = Self.enlargeMark(isWanted: controller.enlargesPicture, state: controller.pictureState)
        return item
    }

    nonisolated static func enlargeMark(isWanted: Bool, state: DisplayScaler.State) -> NSControl.StateValue {
        guard isWanted else { return .off }
        return state == .failed || state == .leftAlone ? .mixed : .on
    }

    /// Something the user has to see without looking for it.
    enum Attention: Equatable {
        /// A permission is missing: the item opens its pane in System Settings.
        case accessibility, inputMonitoring
        /// Offered with a missing Input Monitoring, see `restartItem()`.
        case restart
        case controller(ControllerStatus)
        /// The strip is not connected.
        case display
    }

    /// What the menu shows above everything else. Nothing while all is well. Touch that the user
    /// switched off is no problem, and a controller that only waits for a permission is covered by
    /// the line of that permission. That line is also there when macOS refuses the controller for
    /// lack of Input Monitoring while it still answers that the permission is granted: the answer
    /// a running app gets is the one from its start.
    nonisolated static func attention(controller: ControllerStatus, hasDisplay: Bool,
                                      accessibility: PermissionStatus,
                                      inputMonitoring: PermissionStatus) -> [Attention] {
        var attention: [Attention] = []
        if accessibility != .granted { attention.append(.accessibility) }
        if Self.inputMonitoring(asAnswered: inputMonitoring, controller: controller) != .granted {
            attention += [.inputMonitoring, .restart]
        }
        switch controller {
        case .notFound, .cannotOpen: attention.append(.controller(controller))
        case .connected, .disabled, .needsAccessibility, .needsInputMonitoring: break
        }
        if !hasDisplay { attention.append(.display) }
        return attention
    }

    private func item(for attention: Attention) -> NSMenuItem {
        switch attention {
        case .accessibility:
            return ActionItem(Text.permissionOpenSettings.localized(Text.accessibility.localized)) {
                Permissions.openSettings(.accessibility)
            }
        case .inputMonitoring:
            return ActionItem(Text.permissionOpenSettings.localized(Text.inputMonitoring.localized)) {
                Permissions.openSettings(.inputMonitoring)
            }
        case .restart: return restartItem()
        case .controller(let status): return label(Text.controller.localized(status.text))
        case .display: return label(Text.displayNotFound.localized)
        }
    }

    /// The whole state, whether or not anything is wrong with it.
    private func diagnosticsItem(_ status: ControllerStatus) -> NSMenuItem {
        let diagnostics = submenu()
        diagnostics.addItem(label(Text.controller.localized(status.text)))
        diagnostics.addItem(label(displayStatus))
        diagnostics.addItem(label(permissionStatus(.accessibility, controller.accessibility)))
        diagnostics.addItem(label(permissionStatus(
            .inputMonitoring, Self.inputMonitoring(asAnswered: controller.inputMonitoring, controller: status))))
        if let version = Bundle.main.version {
            diagnostics.addItem(.separator())
            diagnostics.addItem(label(Text.version.localized(version)))
        }

        let item = NSMenuItem(title: Text.diagnostics.localized, action: nil, keyEquivalent: "")
        item.submenu = diagnostics
        return item
    }

    /// What is set up once and then left alone, kept out of the way of what is used every day.
    private func settingsItem() -> NSMenuItem {
        let settings = submenu()

        let testScreen = ActionItem(Text.testScreen.localized) { [controller] in controller.openTestScreen() }
        testScreen.isEnabled = controller.display != nil
        settings.addItem(testScreen)
        let calibrate = ActionItem(Text.calibrate.localized) { [controller] in controller.startCalibration() }
        calibrate.isEnabled = controller.display != nil && controller.deviceState == .seized
        settings.addItem(calibrate)
        let reset = ActionItem(Text.resetCalibration.localized) { [controller] in controller.resetCalibration() }
        reset.isEnabled = controller.isCalibrated
        settings.addItem(reset)

        // How the app behaves. The line above it is drawn only where one of the three is there.
        var behaviour: [NSMenuItem] = []
        // A Mac without a lid has nothing to choose.
        if controller.hasLid {
            behaviour.append(ActionItem(Text.useWithLidClosed.localized,
                                        isOn: controller.usesStripWithLidClosed) { [controller] in
                controller.setUsesStripWithLidClosed(!controller.usesStripWithLidClosed)
            })
        }
        // Login items can only be registered for an app bundle.
        if Bundle.main.isApp { behaviour.append(launchAtLoginItem()) }
        // Only a bundle with translations has languages to choose from.
        let languages = Language.available()
        if languages.count > 1 { behaviour.append(languageItem(languages)) }
        if !behaviour.isEmpty { settings.addItem(.separator()) }
        behaviour.forEach(settings.addItem)
        if let updater = controller.updater {
            settings.addItem(.separator())
            settings.addItem(ActionItem(Text.updateAutomatically.localized, isOn: updater.updatesAutomatically) {
                Task { await updater.setUpdatesAutomatically(!updater.updatesAutomatically) }
            })
            let check = ActionItem(Text.checkForUpdates.localized) { Task { await updater.checkNow() } }
            check.isEnabled = !updater.isBusy
            settings.addItem(check)
        }

        let item = NSMenuItem(title: Text.settings.localized, action: nil, keyEquivalent: "")
        item.submenu = settings
        return item
    }

    /// One entry under Language. No code stands for the language of the system.
    struct LanguageChoice: Equatable {
        var code: String?
        var title: String
        var isOn: Bool
    }

    /// The system first, then every language the bundle carries, each under the name it calls
    /// itself, so that the list reads the same whatever language the menu is in.
    nonisolated static func languageChoices(available: [String], chosen: String?) -> [LanguageChoice] {
        let chosen = Language.chosen(chosen, among: available)
        return [LanguageChoice(code: nil, title: Text.systemLanguage.localized, isOn: chosen == nil)]
            + available.map { LanguageChoice(code: $0, title: Language.name(of: $0), isOn: $0 == chosen) }
    }

    private func languageItem(_ available: [String]) -> NSMenuItem {
        let languages = submenu()
        for (index, choice) in Self.languageChoices(available: available, chosen: controller.language).enumerated() {
            if index == 1 { languages.addItem(.separator()) }
            languages.addItem(ActionItem(choice.title, isOn: choice.isOn) { [controller] in
                controller.setLanguage(choice.code)
            })
        }

        let item = NSMenuItem(title: Text.language.localized, action: nil, keyEquivalent: "")
        item.submenu = languages
        return item
    }

    nonisolated static func controllerStatus(isEnabled: Bool, accessibility: PermissionStatus,
                                             inputMonitoring: PermissionStatus,
                                             device: TouchDeviceState) -> ControllerStatus {
        guard isEnabled else { return .disabled }
        guard accessibility == .granted else { return .needsAccessibility }
        switch device {
        // Without the permission macOS does not show the pointer interface at all, so its absence
        // says nothing about the cable.
        case .disconnected where inputMonitoring != .granted: return .needsInputMonitoring
        case .disconnected: return .notFound
        case .seized: return .connected
        case .failed(kIOReturnNotPermitted): return .needsInputMonitoring
        case .failed(let code): return .cannotOpen(code: UInt32(bitPattern: code))
        }
    }

    private var displayStatus: String {
        guard let display = controller.display else { return Text.displayNotFound.localized }
        let size = Self.displaySize(of: display)
        return Text.displaySize.localized(Int(size.width), Int(size.height))
    }

    /// The size the menu gives for the strip: that of its desktop, and for a strip that shows the
    /// desktop of another display that of its own picture, in pixels.
    nonisolated static func displaySize(of display: DisplayInfo) -> CGSize {
        display.isMirroring ? display.pixelSize : display.bounds.size
    }

    /// Input Monitoring as the menu reports it. A controller that macOS refuses for lack of the
    /// permission settles the matter, whatever a running app is told when it asks.
    nonisolated static func inputMonitoring(asAnswered answer: PermissionStatus,
                                            controller: ControllerStatus) -> PermissionStatus {
        controller == .needsInputMonitoring ? .denied : answer
    }

    private func permissionStatus(_ name: Text, _ status: PermissionStatus) -> String {
        (status == .granted ? Text.permissionGranted : Text.permissionMissing).localized(name.localized)
    }

    private func submenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.userInterfaceLayoutDirection = .ofTexts
        return menu
    }

    private func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Shown while Input Monitoring is missing: the answer macOS gives a running app does not
    /// change when the permission is granted, so the menu would keep saying that it is missing.
    private func restartItem() -> NSMenuItem {
        guard Relaunch.isPossible else { return label(Text.quitAfterGranting.localized) }
        return ActionItem(Text.restartAfterGranting.localized) { Relaunch.run() }
    }

    private func launchAtLoginItem() -> NSMenuItem {
        let service = SMAppService.mainApp
        let status = service.status
        let item = ActionItem(Text.launchAtLogin.localized, isOn: status == .enabled) {
            do {
                switch status {
                case .enabled: try service.unregister()
                case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
                default: try service.register()
                }
            } catch {
                // The title in the language of the app, the reason as the system words it.
                let reason = error.localizedDescription
                Task { _ = await ModalAlert.show(Text.couldNotChangeLaunchAtLogin.localized, reason) }
            }
        }
        if status == .requiresApproval { item.state = .mixed }
        return item
    }
}

extension NSUserInterfaceLayoutDirection {
    /// The way the language the app shows is written. AppKit lays everything out for the language
    /// the app started in, and the one picked under Settings may run the other way.
    static var ofTexts: NSUserInterfaceLayoutDirection {
        Text.isRightToLeft ? .rightToLeft : .leftToRight
    }
}

/// A menu item that runs a closure.
@MainActor
private final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, isOn: Bool = false, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = isOn ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("Menu items are only created in code.")
    }

    @objc private func run() {
        handler()
    }
}
