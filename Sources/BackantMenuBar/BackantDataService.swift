import AppKit
import Foundation

final class ProcessCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private(set) var isCancelled = false

    func attach(_ process: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isCancelled {
            return false
        }
        self.process = process
        return true
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let proc = process
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

/// Thin macOS bridge that delegates ALL Backant auth, account management, project discovery,
/// remote server queries, port detection, and deployments to the shared `backant` CLI engine.
final class BackantDataService {
    static let defaultApiUrl = "https://api.backant.app"
    static let stagingApiUrl = "https://staging-api.backant.app"
    static let localApiUrl = "http://localhost:3000"

    private let fm = FileManager.default
    private let homeDir: URL
    private let desktopReleaseLock = NSLock()
    private var desktopReleaseCheckedAt: Date?
    private var cachedDesktopReleaseAlert: AlertItem?

    init() {
        self.homeDir = fm.homeDirectoryForCurrentUser
    }

    // MARK: - Brand Asset Loader

    static func loadBrandImage(named fileName: String) -> NSImage? {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(fileName),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }

    func apiUrl(for kind: TargetKind) -> String {
        switch kind {
        case .cloud: return Self.defaultApiUrl
        case .staging: return Self.stagingApiUrl
        case .local: return Self.localApiUrl
        case .custom: return Self.defaultApiUrl
        }
    }

    // MARK: - Executable Resolution & Safe Process Runner

    func resolveNodeTool(_ toolName: String) -> String? {
        var candidates: [String] = []
        let nvmDir = homeDir.appendingPathComponent(".nvm/versions/node")
        if let versions = try? fm.contentsOfDirectory(atPath: nvmDir.path) {
            for v in versions.sorted().reversed() {
                candidates.append(nvmDir.appendingPathComponent("\(v)/bin/\(toolName)").path)
            }
        }
        candidates.append(contentsOf: [
            homeDir.appendingPathComponent(".volta/bin/\(toolName)").path,
            homeDir.appendingPathComponent(".asdf/shims/\(toolName)").path,
            "/opt/homebrew/bin/\(toolName)",
            "/usr/local/bin/\(toolName)",
            "/usr/bin/\(toolName)"
        ])
        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    private func shellEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        var pathParts: [String] = []
        let nvmDir = homeDir.appendingPathComponent(".nvm/versions/node")
        if let versions = try? fm.contentsOfDirectory(atPath: nvmDir.path) {
            for v in versions.sorted().reversed() {
                pathParts.append(nvmDir.appendingPathComponent("\(v)/bin").path)
            }
        }
        pathParts.append(contentsOf: [
            homeDir.appendingPathComponent(".volta/bin").path,
            homeDir.appendingPathComponent(".asdf/shims").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ])
        if let existing = env["PATH"], !existing.isEmpty {
            pathParts.append(existing)
        }
        env["PATH"] = pathParts.joined(separator: ":")
        env["BACKANT_NO_UPDATE_NOTIFIER"] = "1"
        return env
    }

    /// Runs a child process safely: drains stdout & stderr concurrently (preventing pipe deadlocks
    /// on >64KB JSON output) and ALWAYS calls `waitUntilExit()` before touching `terminationStatus`.
    private func runProcess(
        _ executable: String,
        args: [String],
        cwd: String? = nil,
        timeoutSeconds: Double = 20,
        cancellationToken: ProcessCancellationToken? = nil
    ) -> (exitCode: Int32, stdout: String, stderr: String, timedOut: Bool) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.environment = shellEnvironment()
        if let cwd = cwd {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }

        if let cancellationToken, !cancellationToken.attach(proc) {
            return (-1, "", "Cancelled", false)
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription, false)
        }

        var outData = Data()
        var errData = Data()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while proc.isRunning && Date() < deadline {
            if cancellationToken?.isCancelled == true {
                proc.terminate()
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        var timedOut = false
        if proc.isRunning {
            timedOut = cancellationToken?.isCancelled != true
            proc.terminate()
            let killDeadline = Date().addingTimeInterval(1.0)
            while proc.isRunning && Date() < killDeadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
            proc.waitUntilExit()
        } else {
            proc.waitUntilExit()
        }

        _ = readGroup.wait(timeout: .now() + 2.0)

        let stdout = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""
        let exitCode: Int32 = timedOut ? -1 : (proc.isRunning ? -1 : proc.terminationStatus)
        return (exitCode, stdout, stderr, timedOut)
    }

    // MARK: - Overview JSON Contract (`backant overview --json`)

    private struct RawOverviewPayload: Decodable {
        struct RawCli: Decodable {
            let installedVersion: String?
            let latestVersion: String?
            let updateAvailable: Bool?
            let binaryPath: String?
            let nodeVersion: String?
            let nodePath: String?
            let npmPath: String?
            let credentialStore: String?
        }

        struct RawAccount: Decodable {
            let id: String
            let label: String
            let target: String
            let targetLabel: String?
            let apiUrl: String
            let dashboardUrl: String?
            let email: String?
            let userId: String?
            let tenantId: String?
            let storage: String?
            let loggedInAt: String?
            let isActive: Bool?
            let status: String?
            let statusDetail: String?
            let serverCount: Int?
        }

        struct RawTarget: Decodable {
            let target: String
            let label: String
            let apiUrl: String
            let dashboardUrl: String
            let loggedIn: Bool
            let accountCount: Int?
            let activeAccountId: String?
            let activeAccountLabel: String?
            let email: String?
            let userId: String?
            let tenantId: String?
            let status: String
            let statusDetail: String?
            let loginHint: String
            let serverCount: Int?
        }

        struct RawProcess: Decodable {
            let pid: Int
            let port: Int
            let label: String
            let command: String
            let cwd: String?
            let matchedProjectName: String?
            let matchedProjectPath: String?
        }

        struct RawProjectLink: Decodable {
            let target: String
            let label: String?
            let apiUrl: String
            let serverId: String?
            let env: String?
            let accountId: String?
            let accountLabel: String?
            let email: String?
            let userId: String?
            let pushedAt: String?
            let detailsUrl: String?
            let studioUrl: String?
            let pinnedAccountMissing: Bool?
            let remoteConfirmed: Bool?
            let remoteMissing: Bool?
        }

        struct RawProject: Decodable {
            struct RawAppAuth: Decodable {
                let enabled: Bool?
                let template: String?
            }
            struct RawCounts: Decodable {
                let routes: Int?
                let models: Int?
                let flows: Int?
                let jobs: Int?
                let services: Int?
            }
            let path: String
            let name: String
            let version: String?
            let applicationAuth: RawAppAuth?
            let counts: RawCounts?
            let activeTarget: String?
            let activeEnv: String?
            let targets: [RawProjectLink]?
            let runningProcesses: [RawProcess]?
        }

        struct RawServer: Decodable {
            let id: String
            let name: String
            let accountId: String?
            let accountLabel: String?
            let target: String
            let targetLabel: String?
            let apiUrl: String
            let email: String?
            let ownerId: String?
            let createdAt: String?
            let detailsUrl: String
            let studioUrl: String
            let localProjectPath: String?
        }

        struct RawAlert: Decodable {
            let id: String
            let severity: String
            let title: String
            let subtitle: String
            let actionTitle: String?
            let actionType: String?
            let actionTarget: String?
        }

        struct RawAiAgent: Decodable {
            let id: String
            let name: String
            let path: String
            let installed: Bool
            let version: String?
            let upToDate: Bool
            let modified: Bool
        }

        struct RawAiAgents: Decodable {
            let cliVersion: String?
            let installedCount: Int?
            let totalCount: Int?
            let allCurrent: Bool?
            let agents: [RawAiAgent]?
        }

        let generatedAt: String?
        let cli: RawCli?
        let aiAgents: RawAiAgents?
        let accounts: [RawAccount]?
        let targets: [RawTarget]?
        let projects: [RawProject]?
        let remoteServers: [RawServer]?
        let runningProcesses: [RawProcess]?
        let alerts: [RawAlert]?
    }

    func loadSnapshot(forceNpmCheck: Bool = false) async -> BackantSnapshot {
        guard let backantBin = resolveNodeTool("backant") else {
            let cli = CliRuntimeInfo(
                isInstalled: false,
                installedVersion: nil,
                latestVersion: nil,
                updateAvailable: false,
                binaryPath: nil,
                nodeVersion: nil,
                nodePath: resolveNodeTool("node"),
                npmPath: resolveNodeTool("npm"),
                credentialStore: "macos-keychain"
            )
            let missingAlert = AlertItem(
                id: "cli-missing",
                severity: .warning,
                title: "Backant CLI is not installed",
                subtitle: "Install backant-cli so Backant Desktop, terminal, and AI agents share one engine.",
                actionTitle: "Install CLI",
                action: .upgradeCli
            )
            return BackantSnapshot(
                generatedAt: Date(),
                cli: cli,
                aiAgents: nil,
                accounts: [],
                targets: [],
                projects: [],
                remoteServers: [],
                runningProcesses: [],
                alerts: [missingAlert],
                loadError: nil
            )
        }

        var args = ["overview", "--json"]
        if forceNpmCheck {
            args.append("--refresh")
        }

        let res = runProcess(backantBin, args: args, timeoutSeconds: 20)
        guard res.exitCode == 0, let data = res.stdout.data(using: .utf8) else {
            let detail = res.timedOut
                ? "Timed out waiting for `backant overview --json`"
                : (res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                    ?? "CLI exited with status \(res.exitCode). If you have an older CLI, click Update CLI.")
            let cli = CliRuntimeInfo(
                isInstalled: true,
                installedVersion: nil,
                latestVersion: nil,
                updateAvailable: false,
                binaryPath: backantBin,
                nodeVersion: nil,
                nodePath: resolveNodeTool("node"),
                npmPath: resolveNodeTool("npm"),
                credentialStore: "macos-keychain"
            )
            return BackantSnapshot(
                generatedAt: Date(),
                cli: cli,
                aiAgents: nil,
                accounts: [],
                targets: [],
                projects: [],
                remoteServers: [],
                runningProcesses: [],
                alerts: [
                    AlertItem(
                        id: "cli-overview-error",
                        severity: .error,
                        title: "Could not load overview from Backant CLI",
                        subtitle: detail,
                        actionTitle: "Update CLI",
                        action: .upgradeCli
                    )
                ],
                loadError: detail
            )
        }

        do {
            let raw = try JSONDecoder().decode(RawOverviewPayload.self, from: data)
            let desktopAlert = await fetchDesktopUpdateAlert(force: forceNpmCheck)
            return mapSnapshot(raw, fallbackBinaryPath: backantBin, desktopAlert: desktopAlert)
        } catch {
            let msg = "Failed to decode CLI overview JSON: \(error.localizedDescription)"
            let cli = CliRuntimeInfo(
                isInstalled: true,
                installedVersion: nil,
                latestVersion: nil,
                updateAvailable: false,
                binaryPath: backantBin,
                nodeVersion: nil,
                nodePath: resolveNodeTool("node"),
                npmPath: resolveNodeTool("npm"),
                credentialStore: "macos-keychain"
            )
            return BackantSnapshot(
                generatedAt: Date(),
                cli: cli,
                aiAgents: nil,
                accounts: [],
                targets: [],
                projects: [],
                remoteServers: [],
                runningProcesses: [],
                alerts: [],
                loadError: msg
            )
        }
    }

    private func isSemverNewer(_ candidate: String, than current: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
                .split(separator: "-", maxSplits: 1)
                .first
                .map(String.init) ?? ""
            let parts = cleaned.split(separator: ".").compactMap { Int($0) }
            return [
                parts.count > 0 ? parts[0] : 0,
                parts.count > 1 ? parts[1] : 0,
                parts.count > 2 ? parts[2] : 0,
            ]
        }
        let a = parse(candidate)
        let b = parse(current)
        for i in 0..<3 {
            if a[i] != b[i] { return a[i] > b[i] }
        }
        return false
    }

    private func readCachedDesktopAlert(force: Bool) -> (hit: Bool, alert: AlertItem?) {
        desktopReleaseLock.lock()
        defer { desktopReleaseLock.unlock() }
        if !force, let checkedAt = desktopReleaseCheckedAt,
           Date().timeIntervalSince(checkedAt) < 6 * 3600 {
            return (true, cachedDesktopReleaseAlert)
        }
        return (false, nil)
    }

    private func writeCachedDesktopAlert(_ alert: AlertItem?) {
        desktopReleaseLock.lock()
        defer { desktopReleaseLock.unlock() }
        desktopReleaseCheckedAt = Date()
        cachedDesktopReleaseAlert = alert
    }

    private func fetchDesktopUpdateAlert(force: Bool) async -> AlertItem? {
        guard let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              !currentVersion.isEmpty else {
            return nil
        }

        let cached = readCachedDesktopAlert(force: force)
        if cached.hit {
            return cached.alert
        }

        guard let url = URL(string: "https://api.github.com/repos/backant-app/backant-desktop/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: 3.0)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            struct ReleasePayload: Decodable {
                let tag_name: String
                let html_url: String
            }
            let payload = try JSONDecoder().decode(ReleasePayload.self, from: data)
            let latest = payload.tag_name.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^v", with: "", options: .regularExpression)

            let alert: AlertItem? = isSemverNewer(latest, than: currentVersion)
                ? AlertItem(
                    id: "desktop-app-update-\(latest)",
                    severity: .update,
                    title: "Backant.app v\(latest) available",
                    subtitle: "Installed: v\(currentVersion). Install in-app and restart automatically.",
                    actionTitle: "Update & Restart",
                    action: .checkForAppUpdates
                )
                : nil

            writeCachedDesktopAlert(alert)
            return alert
        } catch {
            return nil
        }
    }

    private func mapSnapshot(_ raw: RawOverviewPayload, fallbackBinaryPath: String, desktopAlert: AlertItem? = nil) -> BackantSnapshot {
        let cli = CliRuntimeInfo(
            isInstalled: true,
            installedVersion: raw.cli?.installedVersion,
            latestVersion: raw.cli?.latestVersion,
            updateAvailable: raw.cli?.updateAvailable ?? false,
            binaryPath: raw.cli?.binaryPath ?? fallbackBinaryPath,
            nodeVersion: raw.cli?.nodeVersion,
            nodePath: raw.cli?.nodePath ?? resolveNodeTool("node"),
            npmPath: raw.cli?.npmPath ?? resolveNodeTool("npm"),
            credentialStore: raw.cli?.credentialStore ?? "macos-keychain"
        )

        let accounts: [AccountOverview] = (raw.accounts ?? []).map { a in
            let kind = TargetKind(fromRawTarget: a.target)
            return AccountOverview(
                id: a.id,
                label: a.label,
                targetRaw: a.target,
                targetKind: kind,
                targetLabel: a.targetLabel ?? kind.label,
                apiUrl: a.apiUrl,
                dashboardUrl: a.dashboardUrl ?? "https://app.backant.app/dashboard",
                email: a.email,
                userId: a.userId,
                tenantId: a.tenantId,
                storage: a.storage ?? "macos-keychain",
                loggedInAt: a.loggedInAt,
                isActive: a.isActive ?? false,
                status: TargetStatus(fromRaw: a.status ?? "offline"),
                statusDetail: a.statusDetail,
                serverCount: a.serverCount ?? 0
            )
        }

        let targets: [TargetOverview] = (raw.targets ?? []).map { t in
            let kind = TargetKind(fromRawTarget: t.target)
            return TargetOverview(
                id: t.target,
                kind: kind,
                label: t.label,
                apiUrl: t.apiUrl,
                dashboardUrl: t.dashboardUrl,
                loggedIn: t.loggedIn,
                accountCount: t.accountCount ?? 0,
                activeAccountId: t.activeAccountId,
                activeAccountLabel: t.activeAccountLabel,
                email: t.email,
                userId: t.userId,
                tenantId: t.tenantId,
                status: TargetStatus(fromRaw: t.status),
                statusDetail: t.statusDetail,
                loginHint: t.loginHint,
                serverCount: t.serverCount ?? 0
            )
        }

        let mapProc: (RawOverviewPayload.RawProcess) -> RunningProcessInfo = { p in
            RunningProcessInfo(
                pid: p.pid,
                port: p.port,
                label: p.label,
                command: p.command,
                cwd: p.cwd,
                matchedProjectName: p.matchedProjectName,
                matchedProjectPath: p.matchedProjectPath
            )
        }

        let projects: [LocalProjectInfo] = (raw.projects ?? []).map { p in
            let links: [ProjectTargetLinkInfo] = (p.targets ?? []).map { l in
                let kind = TargetKind(fromRawTarget: l.target)
                return ProjectTargetLinkInfo(
                    id: "\(l.target):\(l.serverId ?? ""):\(l.accountId ?? "")",
                    targetKind: kind,
                    targetLabel: l.label ?? kind.label,
                    apiUrl: l.apiUrl,
                    serverId: l.serverId,
                    env: l.env ?? "dev",
                    accountId: l.accountId,
                    accountLabel: l.accountLabel,
                    email: l.email,
                    userId: l.userId,
                    pushedAt: l.pushedAt,
                    detailsUrl: l.detailsUrl,
                    studioUrl: l.studioUrl,
                    pinnedAccountMissing: l.pinnedAccountMissing ?? false,
                    remoteConfirmed: l.remoteConfirmed ?? false,
                    remoteMissing: l.remoteMissing ?? false
                )
            }
            return LocalProjectInfo(
                path: p.path,
                name: p.name,
                version: p.version ?? "0.1.0",
                authEnabled: p.applicationAuth?.enabled ?? false,
                authTemplate: p.applicationAuth?.template,
                counts: ProjectCounts(
                    routes: p.counts?.routes ?? 0,
                    models: p.counts?.models ?? 0,
                    flows: p.counts?.flows ?? 0,
                    jobs: p.counts?.jobs ?? 0,
                    services: p.counts?.services ?? 0
                ),
                activeTarget: p.activeTarget.map { TargetKind(fromRawTarget: $0) },
                activeEnv: p.activeEnv ?? links.first?.env ?? "dev",
                targets: links,
                runningProcesses: (p.runningProcesses ?? []).map(mapProc)
            )
        }

        let servers: [RemoteServerInfo] = (raw.remoteServers ?? []).map { s in
            let kind = TargetKind(fromRawTarget: s.target)
            return RemoteServerInfo(
                id: s.id,
                name: s.name,
                accountId: s.accountId,
                accountLabel: s.accountLabel,
                targetKind: kind,
                targetLabel: s.targetLabel ?? kind.label,
                apiUrl: s.apiUrl,
                email: s.email,
                ownerId: s.ownerId,
                createdAt: s.createdAt,
                detailsUrl: s.detailsUrl,
                studioUrl: s.studioUrl,
                localProjectPath: s.localProjectPath
            )
        }

        let procs = (raw.runningProcesses ?? []).map(mapProc)

        var alerts: [AlertItem] = (raw.alerts ?? []).map { a in
            let action: AlertAction?
            switch a.actionType {
            case "upgradeCli":
                action = .upgradeCli
            case "syncAiAgents":
                action = .syncAiAgents
            case "login":
                action = .login(TargetKind(fromRawTarget: a.actionTarget ?? "cloud"))
            case "openUrl":
                action = a.actionTarget.map { .openUrl($0) }
            case "refresh":
                action = .refresh
            default:
                action = nil
            }
            return AlertItem(
                id: a.id,
                severity: AlertSeverity(fromRaw: a.severity),
                title: a.title,
                subtitle: a.subtitle,
                actionTitle: a.actionTitle,
                action: action
            )
        }
        if let desktopAlert = desktopAlert {
            alerts.insert(desktopAlert, at: 0)
        }

        let aiAgents: AiAgentsSummary? = raw.aiAgents.map { ra in
            let list: [AiAgentSkillInfo] = (ra.agents ?? []).map { item in
                AiAgentSkillInfo(
                    id: item.id,
                    name: item.name,
                    path: item.path,
                    installed: item.installed,
                    version: item.version,
                    upToDate: item.upToDate,
                    modified: item.modified
                )
            }
            return AiAgentsSummary(
                cliVersion: ra.cliVersion ?? cli.installedVersion ?? "—",
                installedCount: ra.installedCount ?? list.filter { $0.installed }.count,
                totalCount: ra.totalCount ?? list.count,
                allCurrent: ra.allCurrent ?? false,
                agents: list
            )
        }

        return BackantSnapshot(
            generatedAt: Date(),
            cli: cli,
            aiAgents: aiAgents,
            accounts: accounts,
            targets: targets,
            projects: projects,
            remoteServers: servers,
            runningProcesses: procs,
            alerts: alerts,
            loadError: nil
        )
    }

    // MARK: - CLI-Backed Auth & Multi-Account Actions

    private struct CliJsonOutcome: Decodable {
        struct AccountInfo: Decodable {
            let id: String?
            let label: String?
            let email: String?
            let storage: String?
        }
        let success: Bool?
        let error: String?
        let account: AccountInfo?
        let count: Int?
    }

    private func parseCliJson(_ stdout: String) -> CliJsonOutcome? {
        guard let data = stdout.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(CliJsonOutcome.self, from: data)
    }

    private func targetFlags(for kind: TargetKind) -> [String] {
        switch kind {
        case .cloud: return []
        case .staging: return ["--staging"]
        case .local: return ["--local"]
        case .custom: return []
        }
    }

    /// Launches OAuth 2.1 + PKCE browser login via `backant login --web --client backant-desktop`.
    func browserLogin(
        target kind: TargetKind,
        label: String?,
        cancellationToken: ProcessCancellationToken? = nil
    ) -> (ok: Bool, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Backant CLI is not installed yet. Install CLI first.")
        }
        var args = ["login", "--web", "--client", "backant-desktop", "--json"]
        args.append(contentsOf: targetFlags(for: kind))
        if let clean = label?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty {
            args.append(contentsOf: ["--label", clean])
        }

        let res = runProcess(backant, args: args, timeoutSeconds: 195, cancellationToken: cancellationToken)
        if cancellationToken?.isCancelled == true {
            return (false, "Cancelled")
        }
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            let accLabel = parsed?.account?.label ?? "Account"
            let email = parsed?.account?.email ?? parsed?.account?.id ?? ""
            return (true, "Signed in as \(accLabel)\(email.isEmpty ? "" : " (\(email))")")
        }
        let err = parsed?.error
            ?? (res.timedOut ? "Browser login timed out." : res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty)
            ?? "Browser login failed."
        return (false, err)
    }

    /// Optional email/password fallback via `backant login --no-browser` (tokens still go straight to Keychain via CLI).
    func passwordLogin(target kind: TargetKind, email: String, password: String, label: String?) -> (ok: Bool, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Backant CLI is not installed yet.")
        }
        var args = [
            "login", "--no-browser",
            "--email", email.trimmingCharacters(in: .whitespacesAndNewlines),
            "--password", password,
            "--json"
        ]
        args.append(contentsOf: targetFlags(for: kind))
        if let clean = label?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty {
            args.append(contentsOf: ["--label", clean])
        }

        let res = runProcess(backant, args: args, timeoutSeconds: 20)
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            let accLabel = parsed?.account?.label ?? "Account"
            return (true, "Signed in as \(accLabel) (\(email))")
        }
        let err = parsed?.error
            ?? res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "Login failed"
        return (false, err)
    }

    func switchAccount(id: String) -> (ok: Bool, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Backant CLI not found.")
        }
        let res = runProcess(backant, args: ["accounts", "switch", id, "--json"], timeoutSeconds: 10)
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            return (true, "Switched to \(parsed?.account?.label ?? id)")
        }
        return (false, parsed?.error ?? "Could not switch account")
    }

    func renameAccount(id: String, newLabel: String) -> (ok: Bool, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Backant CLI not found.")
        }
        let res = runProcess(backant, args: ["accounts", "rename", id, newLabel, "--json"], timeoutSeconds: 10)
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            return (true, "Renamed account to \(newLabel)")
        }
        return (false, parsed?.error ?? "Could not rename account")
    }

    func logoutAccount(id: String) -> (ok: Bool, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Backant CLI not found.")
        }
        let res = runProcess(backant, args: ["accounts", "logout", id, "--json"], timeoutSeconds: 12)
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            return (true, "Signed out and revoked session")
        }
        return (false, parsed?.error ?? "Could not sign out")
    }

    // MARK: - CLI-Backed Project & Runtime Actions

    func scanAndRegisterFolder(_ rootUrl: URL) -> (ok: Bool, count: Int, message: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, 0, "Backant CLI not found.")
        }
        let res = runProcess(backant, args: ["projects", "scan", rootUrl.path, "--json"], timeoutSeconds: 20)
        let parsed = parseCliJson(res.stdout)
        if res.exitCode == 0 && parsed?.success == true {
            let count = parsed?.count ?? 0
            return (true, count, count > 0 ? "Registered \(count) project(s)" : "No Backant projects found")
        }
        return (false, 0, parsed?.error ?? "Failed to scan folder")
    }

    func removeProject(at path: String) -> Bool {
        guard let backant = resolveNodeTool("backant") else { return false }
        let res = runProcess(backant, args: ["projects", "remove", path, "--json"], timeoutSeconds: 10)
        return res.exitCode == 0
    }

    func setActiveProjectTarget(at path: String, target: String, env: String) -> Bool {
        guard let backant = resolveNodeTool("backant") else { return false }
        let res = runProcess(backant, args: ["use", target, "--env", env, "--path", path, "--json"], timeoutSeconds: 10)
        return res.exitCode == 0
    }

    func validateProject(at path: String) -> (ok: Bool, output: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "backant CLI not found in PATH.")
        }
        let res = runProcess(backant, args: ["validate"], cwd: path, timeoutSeconds: 20)
        let combined = [res.stdout, res.stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return (res.exitCode == 0, combined.isEmpty ? (res.exitCode == 0 ? "Validation passed" : "Validation failed") : combined)
    }

    func pushProject(at path: String, target: TargetKind, env: String) -> (ok: Bool, output: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "backant CLI not found in PATH.")
        }
        var args = ["push", "--env", env]
        args.append(contentsOf: targetFlags(for: target))

        let res = runProcess(backant, args: args, cwd: path, timeoutSeconds: 60)
        let combined = [res.stdout, res.stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return (res.exitCode == 0, combined.isEmpty ? (res.exitCode == 0 ? "Push succeeded" : "Push failed") : combined)
    }

    func installOrUpgradeCli() -> (ok: Bool, output: String) {
        guard let npm = resolveNodeTool("npm") else {
            return (false, "npm not found. Install Node.js first (https://nodejs.org) and retry.")
        }
        let res = runProcess(npm, args: ["install", "-g", "backant-cli@latest"], timeoutSeconds: 90)
        let combined = [res.stdout, res.stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return (res.exitCode == 0, combined)
    }

    func syncGlobalAiAgents(force: Bool = false) -> (ok: Bool, message: String, output: String) {
        guard let backant = resolveNodeTool("backant") else {
            return (false, "Install Backant CLI first.", "backant binary not found in PATH.")
        }
        var args = ["skill", "sync", "--global", "--json"]
        if force {
            args.append("--force")
        }
        let res = runProcess(backant, args: args, timeoutSeconds: 20)
        let combined = [res.stdout, res.stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        if res.exitCode == 0 {
            if let data = res.stdout.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let success = obj["success"] as? Bool,
               success {
                let agents = obj["agents"] as? [[String: Any]] ?? []
                let connected = agents.filter { ($0["installed"] as? Bool) == true }.count
                return (true, "Connected \(connected)/\(max(agents.count, 4)) AI coding agents", combined)
            }
            return (true, "AI coding agents synced", combined)
        }
        let errMsg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "Update Backant CLI to v0.5.0+ to enable global AI agent sync."
        return (false, errMsg, combined)
    }

    func stopProcess(pid: Int) -> Bool {
        let res = runProcess("/bin/kill", args: ["-TERM", String(pid)], timeoutSeconds: 3)
        return res.exitCode == 0
    }

    // MARK: - Launch at Login (macOS LaunchAgent)

    private var launchAgentUrl: URL {
        homeDir.appendingPathComponent("Library/LaunchAgents/app.backant.menubar.plist")
    }

    var isLaunchAtLoginEnabled: Bool {
        fm.fileExists(atPath: launchAgentUrl.path)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if !enabled {
            try? fm.removeItem(at: launchAgentUrl)
            return
        }
        let execPath = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let plist: [String: Any] = [
            "Label": "app.backant.menubar",
            "ProgramArguments": [execPath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        try? fm.createDirectory(at: launchAgentUrl.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: launchAgentUrl, options: .atomic)
        }
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
