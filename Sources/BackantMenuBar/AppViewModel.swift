import AppKit
import Foundation
import UserNotifications
import Sparkle

@MainActor
final class AppViewModel: ObservableObject {
    @Published var snapshot: BackantSnapshot?
    @Published var isRefreshing = false
    @Published var selectedSection: SidebarSection = .projects
    @Published var selectedProjectPath: String?
    @Published var serverTargetFilter: TargetKind? = nil
    @Published var searchQuery = ""
    @Published var toastMessage: String?
    @Published var actionOutputs: [String: (ok: Bool, title: String, text: String)] = [:]
    @Published var busyProjectPaths: Set<String> = []
    @Published var isUpgradingCli = false
    @Published var cliInstallLog: (ok: Bool, text: String)?
    @Published var isSyncingAiAgents = false
    @Published var aiAgentSyncLog: (ok: Bool, text: String)?
    @Published var isSwitchingAccountId: String?
    @Published var launchAtLogin: Bool
    @Published var autoUpdateCliAndSkills: Bool
    @Published var dismissedAlertIds: Set<String> = []
    @Published var showLoginSheet = false
    @Published var loginSheetTarget: TargetKind = .cloud

    let service = BackantDataService()
    var onBadgeChanged: ((Int, Int) -> Void)?
    var onOpenMainWindow: (() -> Void)?

    private var timer: Timer?
    private var refreshTickCount = 0
    private var notifiedAlertIds: Set<String> = []
    private var autoAttemptedCliVersions: Set<String> = []
    private var autoAttemptedSkillSyncVersions: Set<String> = []
    private var updaterController: SPUStandardUpdaterController?
    private static let autoUpdateKey = "backant.autoUpdateCliAndSkills"
    private static let dismissedAlertsKey = "backant.dismissedAlertIds"

    init() {
        self.launchAtLogin = service.isLaunchAtLoginEnabled
        self.autoUpdateCliAndSkills = (UserDefaults.standard.object(forKey: Self.autoUpdateKey) as? Bool) ?? true
        let savedDismissed = UserDefaults.standard.stringArray(forKey: Self.dismissedAlertsKey) ?? []
        self.dismissedAlertIds = Set(savedDismissed)
        if Bundle.main.bundleURL.pathExtension == "app" {
            self.updaterController = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
        }
        requestNotificationPermissionIfBundled()
        startAutoRefresh()
    }

    var activeAlerts: [AlertItem] {
        (snapshot?.alerts ?? []).filter { alert in
            if dismissedAlertIds.contains(alert.id) { return false }
            if autoUpdateCliAndSkills, case .upgradeCli = alert.action { return false }
            return true
        }
    }

    var badgeCount: Int {
        activeAlerts.count
    }

    var runningPortCount: Int {
        snapshot?.runningProcesses.count ?? 0
    }

    var primaryActiveAccount: AccountOverview? {
        guard let accounts = snapshot?.accounts else { return nil }
        return accounts.first(where: { $0.targetKind == .cloud && $0.isActive })
            ?? accounts.first(where: { $0.isActive })
            ?? accounts.first
    }

    var isOnboardingComplete: Bool {
        guard let snap = snapshot else { return true }
        let cliOk = snap.cli.isInstalled
        let authOk = !snap.accounts.isEmpty
        let aiOk = snap.aiAgents?.allCurrent == true
        return cliOk && authOk && aiOk
    }

    var aiStarterPrompt: String {
        "I have Backant CLI and its global AI skill installed. Initialize a SaaS backend here (`backant init my-saas --template saas --link`), inspect backant.config.json, add the models and routes I need, run `backant validate`, and deploy with `backant dev` or `backant push --env dev`."
    }

    func openLogin(target: TargetKind = .cloud) {
        loginSheetTarget = target
        showLoginSheet = true
        onOpenMainWindow?()
        Task { await refresh(forceNpmCheck: false) }
    }

    func openMainWindow(section: SidebarSection? = nil, projectPath: String? = nil) {
        if let section = section {
            selectedSection = section
        }
        if let projectPath = projectPath {
            selectedProjectPath = projectPath
            selectedSection = .projects
        }
        onOpenMainWindow?()
        Task { await refresh(forceNpmCheck: false) }
    }

    func startAutoRefresh() {
        Task { await refresh(forceNpmCheck: true) }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.refreshTickCount += 1
                let forceCheck = (self.refreshTickCount % 40 == 0) // ~30 min live npm + DMG check
                await self.refresh(forceNpmCheck: forceCheck)
            }
        }
    }

    func refresh(forceNpmCheck: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let svc = service
        let snap = await Task.detached(priority: .userInitiated) {
            await svc.loadSnapshot(forceNpmCheck: forceNpmCheck)
        }.value
        self.snapshot = snap
        self.isRefreshing = false
        notifyBadgeUpdate()
        deliverNewAlertNotifications(snap.alerts)
        maybeAutoUpdateCliAndSkills(from: snap)
    }

    private func maybeAutoUpdateCliAndSkills(from snap: BackantSnapshot) {
        guard autoUpdateCliAndSkills, !isUpgradingCli, !isSyncingAiAgents else { return }

        if snap.cli.isInstalled, snap.cli.updateAvailable, let latest = snap.cli.latestVersion {
            guard !autoAttemptedCliVersions.contains(latest) else { return }
            autoAttemptedCliVersions.insert(latest)
            installOrUpgradeCli()
            return
        }

        if snap.cli.isInstalled, snap.aiAgents?.allCurrent == false {
            let key = snap.cli.installedVersion ?? "unknown"
            guard !autoAttemptedSkillSyncVersions.contains(key) else { return }
            autoAttemptedSkillSyncVersions.insert(key)
            syncGlobalAiAgents(force: false)
        }
    }

    private func notifyBadgeUpdate() {
        onBadgeChanged?(badgeCount, runningPortCount)
    }

    func dismissAlert(_ id: String) {
        dismissedAlertIds.insert(id)
        UserDefaults.standard.set(Array(dismissedAlertIds), forKey: Self.dismissedAlertsKey)
        notifyBadgeUpdate()
    }

    func copyToClipboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied \(label)")
    }

    func openUrl(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func openInFinder(_ path: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func openInTerminal(_ path: String) {
        let escaped = path.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\" to do script \"cd \\\"\(escaped)\\\"\" & activate"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    func openDevModeInTerminal(_ path: String) {
        let escaped = path.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\" to do script \"cd \\\"\(escaped)\\\" && backant dev\" & activate"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    // MARK: - Multi-Account Actions (delegated to CLI)

    func switchAccount(_ account: AccountOverview) {
        guard isSwitchingAccountId == nil else { return }
        isSwitchingAccountId = account.id
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.switchAccount(id: account.id)
            await MainActor.run {
                self.isSwitchingAccountId = nil
                self.showToast(res.message)
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    func renameAccount(_ account: AccountOverview, to newLabel: String) {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.renameAccount(id: account.id, newLabel: trimmed)
            await MainActor.run {
                self.showToast(res.message)
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    func logoutAccount(_ account: AccountOverview) {
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.logoutAccount(id: account.id)
            await MainActor.run {
                self.showToast(res.message)
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    // MARK: - Project & CLI Actions

    func validateProject(_ path: String) {
        guard !busyProjectPaths.contains(path) else { return }
        busyProjectPaths.insert(path)
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.validateProject(at: path)
            await MainActor.run {
                self.busyProjectPaths.remove(path)
                self.actionOutputs[path] = (res.ok, "Validate", res.output)
                self.showToast(res.ok ? "Validation passed" : "Validation failed")
            }
        }
    }

    func pushProject(_ path: String, target: TargetKind, env: String) {
        guard !busyProjectPaths.contains(path) else { return }
        busyProjectPaths.insert(path)
        showToast("Pushing to \(target.label) (\(env))…")
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.pushProject(at: path, target: target, env: env)
            await MainActor.run {
                self.busyProjectPaths.remove(path)
                self.actionOutputs[path] = (res.ok, "Push → \(target.shortLabel) (\(env))", res.output)
                self.showToast(res.ok ? "Pushed to \(target.label)" : "Push failed")
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    func removeProject(_ path: String) {
        let svc = service
        Task.detached(priority: .userInitiated) {
            let ok = svc.removeProject(at: path)
            await MainActor.run {
                if ok {
                    self.showToast("Removed from registry")
                    Task { await self.refresh(forceNpmCheck: false) }
                }
            }
        }
    }

    func setActiveTarget(projectPath: String, target: TargetKind, env: String) {
        let targetArg: String
        switch target {
        case .cloud: targetArg = "cloud"
        case .staging: targetArg = "staging"
        case .local: targetArg = "local"
        case .custom: targetArg = "cloud"
        }
        let svc = service
        Task.detached(priority: .userInitiated) {
            let ok = svc.setActiveProjectTarget(at: projectPath, target: targetArg, env: env)
            await MainActor.run {
                if ok {
                    self.showToast("Active target: \(target.label) (\(env))")
                    Task { await self.refresh(forceNpmCheck: false) }
                } else {
                    self.showToast("Could not update active target")
                }
            }
        }
    }

    func stopProcess(_ proc: RunningProcessInfo) {
        let svc = service
        Task.detached(priority: .userInitiated) {
            let ok = svc.stopProcess(pid: proc.pid)
            try? await Task.sleep(nanoseconds: 400_000_000)
            await MainActor.run {
                self.showToast(ok ? "Stopped port :\(proc.portText)" : "Could not stop process")
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    func installOrUpgradeCli() {
        guard !isUpgradingCli else { return }
        isUpgradingCli = true
        let isInstalled = snapshot?.cli.isInstalled ?? false
        showToast(isInstalled ? "Updating backant-cli…" : "Installing backant-cli…")
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.installOrUpgradeCli()
            var syncSummary = ""
            if res.ok {
                let syncRes = svc.syncGlobalAiAgents(force: false)
                if syncRes.ok {
                    syncSummary = "\n\(syncRes.message)"
                }
            }
            let combinedOutput = res.output + syncSummary
            await MainActor.run {
                self.isUpgradingCli = false
                self.cliInstallLog = (res.ok, combinedOutput)
                self.showToast(
                    res.ok
                        ? (isInstalled ? "CLI updated & AI agents synced!" : "CLI installed & AI agents connected!")
                        : "CLI install failed"
                )
                Task { await self.refresh(forceNpmCheck: true) }
            }
        }
    }

    func syncGlobalAiAgents(force: Bool = false) {
        guard !isSyncingAiAgents else { return }
        isSyncingAiAgents = true
        showToast("Connecting AI coding agents…")
        let svc = service
        Task.detached(priority: .userInitiated) {
            let res = svc.syncGlobalAiAgents(force: force)
            await MainActor.run {
                self.isSyncingAiAgents = false
                self.aiAgentSyncLog = (res.ok, res.message)
                self.showToast(res.message)
                Task { await self.refresh(forceNpmCheck: false) }
            }
        }
    }

    func scanFolderWithPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan Folder"
        panel.message = "Choose a folder containing Backant projects (backant.config.json / bestudio.config.json)"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            let svc = service
            Task.detached(priority: .userInitiated) {
                let res = svc.scanAndRegisterFolder(url)
                await MainActor.run {
                    self.showToast(res.message)
                    Task { await self.refresh(forceNpmCheck: false) }
                }
            }
        }
    }

    func toggleLaunchAtLogin() {
        launchAtLogin.toggle()
        service.setLaunchAtLogin(launchAtLogin)
        showToast(launchAtLogin ? "Launch at Login enabled" : "Launch at Login disabled")
    }

    func toggleAutoUpdateCliAndSkills() {
        autoUpdateCliAndSkills.toggle()
        UserDefaults.standard.set(autoUpdateCliAndSkills, forKey: Self.autoUpdateKey)
        showToast(autoUpdateCliAndSkills ? "Auto-update CLI & AI enabled" : "Auto-update CLI & AI disabled")
        if autoUpdateCliAndSkills, let snap = snapshot {
            maybeAutoUpdateCliAndSkills(from: snap)
        }
    }

    func handleAlertAction(_ action: AlertAction) {
        switch action {
        case .upgradeCli:
            selectedSection = .settings
            installOrUpgradeCli()
        case .syncAiAgents:
            syncGlobalAiAgents()
        case .checkForAppUpdates:
            checkForAppUpdates()
        case .login(let target):
            openLogin(target: target)
        case .openUrl(let url):
            openUrl(url)
        case .refresh:
            Task { await refresh(forceNpmCheck: true) }
        }
    }

    func checkForAppUpdates() {
        if let updaterController {
            updaterController.checkForUpdates(nil)
        } else {
            showToast("In-app updates require the bundled Backant.app")
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - macOS Notification Center

    private var isProperAppBundle: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private func requestNotificationPermissionIfBundled() {
        guard isProperAppBundle else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }

    private func deliverNewAlertNotifications(_ alerts: [AlertItem]) {
        guard isProperAppBundle else { return }
        for alert in alerts {
            if notifiedAlertIds.contains(alert.id) { continue }
            notifiedAlertIds.insert(alert.id)
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.subtitle
            content.sound = .default
            let request = UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }
}
