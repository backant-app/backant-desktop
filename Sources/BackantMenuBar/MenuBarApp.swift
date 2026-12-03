import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private var mainWindow: NSWindow?
    private var viewModel: AppViewModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        if let dockIcon = BackantDataService.loadBrandImage(named: "backant-dock-icon-1024.png") {
            NSApp.applicationIconImage = dockIcon
        }

        setupMainMenu()

        viewModel = AppViewModel()
        viewModel.onBadgeChanged = { [weak self] badgeCount, runningPorts in
            self?.updateStatusButton(badgeCount: badgeCount, runningPorts: runningPorts)
        }
        viewModel.onOpenMainWindow = { [weak self] in
            self?.showMainWindow()
        }

        statusMenu = NSMenu()
        statusMenu.delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = statusMenu
        if statusItem.button != nil {
            updateStatusButton(badgeCount: 0, runningPorts: 0)
        }

        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: - Main Desktop Window

    private func showMainWindow() {
        if mainWindow == nil {
            let hosting = NSHostingController(rootView: MainWindowView(vm: viewModel))
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 650),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.title = "Backant"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.minSize = NSSize(width: 880, height: 580)
            win.contentViewController = hosting
            win.delegate = self
            win.center()
            win.isReleasedWhenClosed = false
            mainWindow = win
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - App Menu Bar (⌘O, ⌘L, ⌘R, ⌘W, ⌘Q)

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Open Backant", action: #selector(menuOpenWindow), keyEquivalent: "o")
        appMenu.addItem(withTitle: "Sign In…", action: #selector(menuOpenLogin), keyEquivalent: "l")
        appMenu.addItem(withTitle: "Refresh", action: #selector(menuRefresh), keyEquivalent: "r")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Backant", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Backant", action: #selector(menuQuit), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Docker-style Native macOS Status Bar Menu

    func menuWillOpen(_ menu: NSMenu) {
        rebuildStatusMenu()
        Task { await viewModel.refresh(forceNpmCheck: false) }
    }

    private func rebuildStatusMenu() {
        statusMenu.removeAllItems()
        let snap = viewModel.snapshot

        // 1. Clean single-line status header
        let statusText: String
        let statusColor: NSColor
        if let firstErr = viewModel.activeAlerts.first(where: { $0.severity == .error }) {
            statusText = firstErr.title
            statusColor = .systemRed
        } else if let cli = snap?.cli, !cli.isInstalled {
            statusText = "Backant CLI not installed"
            statusColor = .systemOrange
        } else if let active = viewModel.primaryActiveAccount {
            let ver = snap?.cli.installedVersion.map { "v\($0) · " } ?? ""
            statusText = "\(ver)\(active.label) (\(active.email ?? active.id))"
            statusColor = .systemGreen
        } else {
            let ver = snap?.cli.installedVersion.map { " v\($0)" } ?? ""
            statusText = "Backant\(ver) is running"
            statusColor = .systemGreen
        }
        let statusItemRow = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusItemRow.isEnabled = false
        statusItemRow.image = makeStatusDot(color: statusColor)
        statusMenu.addItem(statusItemRow)

        // Actionable alerts directly visible when the orange badge is shown (never a mystery number)
        if !viewModel.activeAlerts.isEmpty {
            statusMenu.addItem(.separator())
            for alert in viewModel.activeAlerts.prefix(3) {
                let alertItem = makeMenuItem(
                    alert.title,
                    symbol: alert.severity == .error ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill",
                    action: #selector(menuHandleAlert(_:))
                )
                alertItem.image = makeStatusDot(color: alert.severity == .error ? .systemRed : .systemOrange)
                alertItem.representedObject = alert.action
                statusMenu.addItem(alertItem)
            }
        }

        statusMenu.addItem(.separator())

        // 2. Primary actions
        statusMenu.addItem(makeMenuItem("Open Backant", symbol: "macwindow", action: #selector(menuOpenWindow), key: "o"))
        statusMenu.addItem(makeMenuItem("Sign in via Browser…", symbol: "person.badge.plus", action: #selector(menuOpenLogin), key: "l"))

        // Quick Switch Account submenu
        let accounts = snap?.accounts ?? []
        if !accounts.isEmpty {
            let accMenuItem = makeMenuItem("Accounts (\(String(accounts.count)))", symbol: "person.2", action: nil)
            let accSub = NSMenu()
            for acc in accounts {
                let title = "\(acc.label) [\(acc.targetKind.shortLabel)] — \(acc.email ?? acc.id)"
                let item = NSMenuItem(title: title, action: #selector(menuSwitchAccount(_:)), keyEquivalent: "")
                item.target = self
                item.state = acc.isActive ? .on : .off
                item.representedObject = acc
                accSub.addItem(item)
            }
            accSub.addItem(.separator())
            accSub.addItem(makeMenuItem("Manage Accounts…", symbol: "person.crop.circle", action: #selector(menuOpenAccounts)))
            accMenuItem.submenu = accSub
            statusMenu.addItem(accMenuItem)
        }

        // 3. Running local dev servers (only if active)
        if let procs = snap?.runningProcesses, !procs.isEmpty {
            statusMenu.addItem(.separator())
            let header = NSMenuItem(title: "Running Now (\(String(procs.count)))", action: nil, keyEquivalent: "")
            header.isEnabled = false
            statusMenu.addItem(header)

            for proc in procs.prefix(5) {
                let label = proc.matchedProjectName ?? proc.label
                let item = makeMenuItem("\(label)  :\(proc.portText)", symbol: "circle.fill", action: #selector(menuOpenUrl(_:)))
                item.image = makeStatusDot(color: .systemGreen)
                item.representedObject = proc.localhostUrl
                statusMenu.addItem(item)
            }
        }

        // 4. Projects & Web Dashboards submenus
        statusMenu.addItem(.separator())

        let projectsItem = makeMenuItem("Projects (\(String(snap?.projects.count ?? 0)))", symbol: "folder", action: nil)
        let projectsSub = NSMenu()
        if let projects = snap?.projects, !projects.isEmpty {
            for proj in projects {
                let tag = (proj.primaryHostedLink ?? proj.targets.first)?.targetKind.shortLabel ?? "LOCAL"
                let pItem = NSMenuItem(title: "\(proj.name)  [\(tag)]", action: nil, keyEquivalent: "")
                let pSub = NSMenu()

                if let hosted = proj.primaryHostedLink, let studioUrl = hosted.studioUrl {
                    let sItem = makeMenuItem("Open in \(hosted.targetKind.studioButtonLabel) ↗", symbol: "safari", action: #selector(menuOpenUrl(_:)))
                    sItem.representedObject = studioUrl
                    pSub.addItem(sItem)
                }

                let inspectItem = makeMenuItem("Inspect in Backant", symbol: "macwindow", action: #selector(menuInspectProject(_:)))
                inspectItem.representedObject = proj.path
                pSub.addItem(inspectItem)

                let finderItem = makeMenuItem("Reveal in Finder", symbol: "folder", action: #selector(menuRevealFinder(_:)))
                finderItem.representedObject = proj.path
                pSub.addItem(finderItem)

                pItem.submenu = pSub
                projectsSub.addItem(pItem)
            }
        } else {
            let none = NSMenuItem(title: "No projects registered", action: nil, keyEquivalent: "")
            none.isEnabled = false
            projectsSub.addItem(none)
        }
        projectsSub.addItem(.separator())
        projectsSub.addItem(makeMenuItem("Scan Folder…", symbol: "folder.badge.plus", action: #selector(menuScanFolder)))
        projectsItem.submenu = projectsSub
        statusMenu.addItem(projectsItem)

        let dashboardsItem = makeMenuItem("Web Dashboards", symbol: "globe", action: nil)
        let dashSub = NSMenu()
        let prodDash = makeMenuItem("Production (app.backant.app)", symbol: "arrow.up.right", action: #selector(menuOpenUrl(_:)))
        prodDash.representedObject = "https://app.backant.app/dashboard"
        dashSub.addItem(prodDash)
        let stgDash = makeMenuItem("Staging (staging-app.backant.app)", symbol: "arrow.up.right", action: #selector(menuOpenUrl(_:)))
        stgDash.representedObject = "https://staging-app.backant.app/dashboard"
        dashSub.addItem(stgDash)
        dashboardsItem.submenu = dashSub
        statusMenu.addItem(dashboardsItem)

        // 5. CLI & Runtime / Launch at Login / Refresh / Quit
        statusMenu.addItem(.separator())

        if let cli = snap?.cli {
            if !cli.isInstalled {
                statusMenu.addItem(makeMenuItem("Install Backant CLI…", symbol: "arrow.down.circle", action: #selector(menuUpgradeCli)))
            } else if cli.updateAvailable, let lat = cli.latestVersion {
                statusMenu.addItem(makeMenuItem("Update CLI (v\(lat) available)", symbol: "arrow.down.circle", action: #selector(menuUpgradeCli)))
            } else {
                let ver = cli.installedVersion ?? "—"
                statusMenu.addItem(makeMenuItem("CLI & Runtime (v\(ver))", symbol: "terminal", action: #selector(menuOpenCliRuntime)))
            }
        }

        let loginToggle = NSMenuItem(title: "Launch at Login", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        loginToggle.target = self
        loginToggle.state = viewModel.launchAtLogin ? .on : .off
        statusMenu.addItem(loginToggle)

        statusMenu.addItem(makeMenuItem("Refresh", symbol: "arrow.clockwise", action: #selector(menuRefresh), key: "r"))
        statusMenu.addItem(.separator())
        statusMenu.addItem(makeMenuItem("Quit Backant", symbol: "power", action: #selector(menuQuit), key: "q"))
    }

    private func makeMenuItem(_ title: String, symbol: String, action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            img.isTemplate = true
            item.image = img
        }
        return item
    }

    private func makeStatusDot(color: NSColor) -> NSImage {
        let size = NSSize(width: 10, height: 10)
        let img = NSImage(size: size, flipped: false) { _ in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: 8, height: 8)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }

    @objc private func menuOpenWindow() { showMainWindow() }
    @objc private func menuOpenLogin() { viewModel.openLogin(target: .cloud) }
    @objc private func menuOpenAccounts() { viewModel.openMainWindow(section: .accounts) }
    @objc private func menuOpenCliRuntime() { viewModel.openMainWindow(section: .cliRuntime) }
    @objc private func menuRefresh() { Task { await viewModel.refresh(forceNpmCheck: true) } }
    @objc private func menuScanFolder() { viewModel.scanFolderWithPanel() }
    @objc private func menuUpgradeCli() {
        viewModel.openMainWindow(section: .cliRuntime)
        viewModel.installOrUpgradeCli()
    }
    @objc private func menuToggleLaunchAtLogin() { viewModel.toggleLaunchAtLogin() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    @objc private func menuSwitchAccount(_ sender: NSMenuItem) {
        if let acc = sender.representedObject as? AccountOverview {
            viewModel.switchAccount(acc)
        }
    }

    @objc private func menuOpenUrl(_ sender: NSMenuItem) {
        if let urlStr = sender.representedObject as? String {
            viewModel.openUrl(urlStr)
        }
    }

    @objc private func menuInspectProject(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String {
            viewModel.openMainWindow(projectPath: path)
        }
    }

    @objc private func menuRevealFinder(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String {
            viewModel.openInFinder(path)
        }
    }

    @objc private func menuHandleAlert(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? AlertAction {
            viewModel.handleAlertAction(action)
        } else {
            showMainWindow()
        }
    }

    // MARK: - Properly Scaled Menu Bar Ant Icon + Actionable Badge Only

    private func updateStatusButton(badgeCount: Int, runningPorts: Int) {
        guard let button = statusItem.button else { return }
        button.image = loadMenuBarAntIcon()
        button.imagePosition = .imageLeft

        if badgeCount > 0 {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.systemOrange
            ]
            button.attributedTitle = NSAttributedString(string: " \(String(badgeCount))", attributes: attrs)
            button.toolTip = "Backant — \(String(badgeCount)) alert(s) need attention"
        } else {
            button.title = ""
            button.toolTip = runningPorts > 0
                ? "Backant — \(String(runningPorts)) local server(s) running"
                : "Backant"
        }
    }

    private func loadMenuBarAntIcon() -> NSImage {
        if let raw = BackantDataService.loadBrandImage(named: "backant-menubar-ant.png") {
            let resized = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                raw.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
                return true
            }
            resized.isTemplate = true
            return resized
        }
        let fallback = NSImage(systemSymbolName: "ant.fill", accessibilityDescription: "Backant") ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }
}

@main
struct BackantMenuBarEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
