import Foundation

enum TargetKind: String, Codable, CaseIterable, Identifiable {
    case cloud
    case staging
    case local
    case custom

    var id: String { rawValue }

    init(fromRawTarget raw: String) {
        switch raw.lowercased() {
        case "cloud": self = .cloud
        case "staging": self = .staging
        case "local": self = .local
        default: self = .custom
        }
    }

    var label: String {
        switch self {
        case .cloud: return "Cloud (Prod)"
        case .staging: return "Staging"
        case .local: return "Local"
        case .custom: return "Custom"
        }
    }

    var shortLabel: String {
        switch self {
        case .cloud: return "PROD"
        case .staging: return "STAGING"
        case .local: return "LOCAL"
        case .custom: return "CUSTOM"
        }
    }

    var studioButtonLabel: String {
        switch self {
        case .cloud: return "app.backant.app"
        case .staging: return "Staging Studio"
        case .local: return "Local Studio"
        case .custom: return "Studio"
        }
    }
}

enum TargetStatus: String {
    case online
    case degraded
    case expired
    case offline
    case unauthenticated

    init(fromRaw raw: String) {
        self = TargetStatus(rawValue: raw.lowercased()) ?? .offline
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case projects = "Projects"
    case servers = "Remote Servers"
    case cliRuntime = "CLI & Runtime"
    case accounts = "Accounts & Stacks"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .projects: return "folder"
        case .servers: return "server.rack"
        case .cliRuntime: return "terminal"
        case .accounts: return "person.crop.circle"
        }
    }
}

struct CliRuntimeInfo {
    let isInstalled: Bool
    let installedVersion: String?
    let latestVersion: String?
    let updateAvailable: Bool
    let binaryPath: String?
    let nodeVersion: String?
    let nodePath: String?
    let npmPath: String?
    let credentialStore: String
}

struct AccountOverview: Identifiable {
    let id: String
    let label: String
    let targetRaw: String
    let targetKind: TargetKind
    let targetLabel: String
    let apiUrl: String
    let dashboardUrl: String
    let email: String?
    let userId: String?
    let tenantId: String?
    let storage: String
    let loggedInAt: String?
    let isActive: Bool
    let status: TargetStatus
    let statusDetail: String?
    let serverCount: Int
}

struct TargetOverview: Identifiable {
    let id: String
    let kind: TargetKind
    let label: String
    let apiUrl: String
    let dashboardUrl: String
    let loggedIn: Bool
    let accountCount: Int
    let activeAccountId: String?
    let activeAccountLabel: String?
    let email: String?
    let userId: String?
    let tenantId: String?
    let status: TargetStatus
    let statusDetail: String?
    let loginHint: String
    let serverCount: Int
}

struct RemoteServerInfo: Identifiable {
    let id: String
    let name: String
    let accountId: String?
    let accountLabel: String?
    let targetKind: TargetKind
    let targetLabel: String
    let apiUrl: String
    let email: String?
    let ownerId: String?
    let createdAt: String?
    let detailsUrl: String
    let studioUrl: String
    var localProjectPath: String?
}

struct ProjectTargetLinkInfo: Identifiable {
    let id: String
    let targetKind: TargetKind
    let targetLabel: String
    let apiUrl: String
    let serverId: String?
    let env: String
    let accountId: String?
    let accountLabel: String?
    let email: String?
    let userId: String?
    let pushedAt: String?
    let detailsUrl: String?
    let studioUrl: String?
    let pinnedAccountMissing: Bool
    let remoteConfirmed: Bool
    let remoteMissing: Bool
}

struct ProjectCounts {
    let routes: Int
    let models: Int
    let flows: Int
    let jobs: Int
    let services: Int
}

struct RunningProcessInfo: Identifiable, Hashable {
    var id: String { "\(pid):\(port)" }
    let pid: Int
    let port: Int
    let label: String
    let command: String
    let cwd: String?
    var matchedProjectName: String?
    var matchedProjectPath: String?

    var portText: String { String(port) }
    var localhostUrl: String { "http://localhost:\(String(port))" }
}

struct LocalProjectInfo: Identifiable {
    var id: String { path }
    let path: String
    let name: String
    let version: String
    let authEnabled: Bool
    let authTemplate: String?
    let counts: ProjectCounts
    let activeTarget: TargetKind?
    let activeEnv: String
    let targets: [ProjectTargetLinkInfo]
    let runningProcesses: [RunningProcessInfo]

    var effectiveActiveTarget: TargetKind? {
        activeTarget ?? targets.first?.targetKind
    }

    var activeTargetLink: ProjectTargetLinkInfo? {
        guard let target = effectiveActiveTarget else { return primaryHostedLink }
        return targets.first(where: { $0.targetKind == target }) ?? primaryHostedLink
    }

    var activeBadgeText: String {
        guard let target = effectiveActiveTarget else { return "Unlinked" }
        switch target {
        case .cloud:
            return "Cloud (\(activeEnv))"
        case .staging:
            return "Staging (\(activeEnv))"
        case .local:
            if let proc = runningProcesses.first {
                return "Local (:\(proc.port))"
            }
            return "Local (Stopped)"
        case .custom:
            return "Custom (\(activeEnv))"
        }
    }

    /// Prefer hosted target (Cloud > Staging) when opening primary Studio link.
    var primaryHostedLink: ProjectTargetLinkInfo? {
        targets.first(where: { $0.targetKind == .cloud && $0.studioUrl != nil })
            ?? targets.first(where: { $0.targetKind == .staging && $0.studioUrl != nil })
    }
}

enum AlertSeverity: String {
    case update
    case warning
    case error

    init(fromRaw raw: String) {
        self = AlertSeverity(rawValue: raw.lowercased()) ?? .warning
    }
}

enum AlertAction {
    case upgradeCli
    case syncAiAgents
    case checkForAppUpdates
    case login(TargetKind)
    case openUrl(String)
    case refresh
}

struct AiAgentSkillInfo: Identifiable {
    let id: String
    let name: String
    let path: String
    let installed: Bool
    let version: String?
    let upToDate: Bool
    let modified: Bool
}

struct AiAgentsSummary {
    let cliVersion: String
    let installedCount: Int
    let totalCount: Int
    let allCurrent: Bool
    let agents: [AiAgentSkillInfo]
}

struct AlertItem: Identifiable {
    let id: String
    let severity: AlertSeverity
    let title: String
    let subtitle: String
    let actionTitle: String?
    let action: AlertAction?
}

struct BackantSnapshot {
    let generatedAt: Date
    let cli: CliRuntimeInfo
    let aiAgents: AiAgentsSummary?
    let accounts: [AccountOverview]
    let targets: [TargetOverview]
    let projects: [LocalProjectInfo]
    let remoteServers: [RemoteServerInfo]
    let runningProcesses: [RunningProcessInfo]
    let alerts: [AlertItem]
    let loadError: String?
}
