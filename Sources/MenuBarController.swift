import AppKit
import Combine
import SwiftUI

/// The status item: its icon and percentage, the popover, and the right-click menu.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let usage: UsageStore
    private let claudeCode: ClaudeCodeStore
    private var shownState: MenuBarState?
    private var outsideClickMonitor: Any?
    /// Reads Claude Code's sessions and replies again while the popup is open.
    private var claudeCodeTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(usage: UsageStore, status: StatusStore, updates: UpdateStore, prefs: Preferences,
         claudeCode: ClaudeCodeStore) {
        self.usage = usage
        self.claudeCode = claudeCode
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        // Redraw when the usage changes, and every 30 s so old data turns gray on time.
        // objectWillChange fires before the change, so look on the next run loop pass.
        usage.objectWillChange
            .merge(with: Timer.publish(every: 30, on: .main, in: .common).autoconnect().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.render() }
            .store(in: &cancellables)
        render()

        popover.contentSize = NSSize(width: 360, height: 320)   // a first guess; SwiftUI sets the real size
        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: UsageView(usage: usage, status: status, updates: updates, prefs: prefs,
                                                           claudeCode: claudeCode))
        // Hand SwiftUI's size to the popover as preferredContentSize. The default sizing
        // (min/intrinsic/max-size constraints, no preferredContentSize) leaves the popover
        // positioned for the 320pt guess while its window grows upward to fit the content,
        // pushing the top of the popup above the screen (seen with the macOS 27 SDK).
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
    }

    func setAppearance(_ appearance: NSAppearance?) {
        popover.appearance = appearance
    }

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            openPopover()
        }
    }

    private func render() {
        guard let button = statusItem.button else { return }
        let now = Date()
        let tooltip = usage.tooltip(now: now)
        if button.toolTip != tooltip { button.toolTip = tooltip }
        let state = usage.menuBarState(now: now)
        guard state != shownState else { return }
        shownState = state
        Self.show(state, on: button)
    }

    /// Sets the symbol and the text for a state.
    static func show(_ state: MenuBarState, on button: NSButton) {
        switch state {
        case .noData:
            button.image = MenuBarIcon.image(color: MenuBarIcon.inactiveColor)
            button.title = ""
        case .cookieRejected:
            button.image = MenuBarIcon.image(color: MenuBarIcon.inactiveColor)
            button.title = " !"
        case .stale(let percent):
            button.image = MenuBarIcon.image(color: MenuBarIcon.inactiveColor)
            button.attributedTitle = NSAttributedString(string: " \(percent)%", attributes: [
                .font: NSFont.menuBarFont(ofSize: 0),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        case .current(let percent, let level, let weekly):
            button.image = MenuBarIcon.image(color: level.color, weekly: weekly)
            button.title = " \(percent)%"
        case .extraUsage(let spent, let weekly):
            button.image = MenuBarIcon.image(color: UsageLevel.critical.color, weekly: weekly)
            button.title = " \(spent)"
        case .waiting(let timeLeft, let weekly):
            button.image = MenuBarIcon.image(color: UsageLevel.critical.color, weekly: weekly)
            button.title = " " + (timeLeft ?? "100%")
        }
    }

    private func openPopover() {
        guard let button = statusItem.button else { return }
        refreshClaudeCode()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Sessions change state by the second; a few files, read again every 5 s.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshClaudeCode() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        claudeCodeTimer = timer
        // A transient popover doesn't always close on clicks in other apps; this does.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.popover.performClose(nil) }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        claudeCodeTimer?.invalidate()
        claudeCodeTimer = nil
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    private func refreshClaudeCode() {
        claudeCode.refresh(organization: usage.organizationID)
    }

    @objc private func handleClick() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "Toggle Usage (⌘U)", action: #selector(togglePopover), keyEquivalent: "u")
        toggle.keyEquivalentModifierMask = .command
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }
}
