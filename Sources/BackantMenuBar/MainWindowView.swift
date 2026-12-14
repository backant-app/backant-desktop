import SwiftUI

/// Full native macOS Desktop Window for Backant (`Keep in Dock` friendly).
/// Powered 100% by the shared `backant` CLI engine (`backant overview --json`).
struct MainWindowView: View {
    @ObservedObject var vm: AppViewModel
    @State private var confirmProdPushProject: LocalProjectInfo?
    @State private var expandedProjectPath: String?
    @State private var renamingAccount: AccountOverview?
    @State private var renameDraft = ""

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 255)
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))

                if let toast = vm.toastMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(toast)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                    .clipShape(Capsule())
                    .shadow(radius: 8, y: 3)
                    .padding(18)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(isPresented: $vm.showLoginSheet) {
            LoginSheetView(vm: vm, isPresented: $vm.showLoginSheet, selectedTarget: vm.loginSheetTarget)
        }
        .sheet(item: $renamingAccount) { account in
            VStack(alignment: .leading, spacing: 14) {
                Text("Rename Account")
                    .font(.system(size: 15, weight: .bold))
                Text(account.email ?? account.id)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                TextField("Account label (e.g. Personal, Work)", text: $renameDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { commitRename(account) }
                HStack {
                    Spacer()
                    Button("Cancel") { renamingAccount = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") { commitRename(account) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 340)
        }
        .alert(
            "Push to Production?",
            isPresented: Binding(
                get: { confirmProdPushProject != nil },
                set: { if !$0 { confirmProdPushProject = nil } }
            ),
            presenting: confirmProdPushProject
        ) { project in
            Button("Cancel", role: .cancel) {}
            Button("Push to Cloud (prod)", role: .destructive) {
                vm.pushProject(project.path, target: .cloud, env: "prod")
            }
        } message: { project in
            let cloudLink = project.targets.first(where: { $0.targetKind == .cloud })
            let accText = cloudLink?.accountLabel.map { "\($0) (\(cloudLink?.email ?? ""))" }
                ?? vm.snapshot?.targets.first(where: { $0.kind == .cloud })?.activeAccountLabel
                ?? "Active Cloud account"
            Text("Project: \(project.name)\nAccount: \(accText)\nTarget: Cloud (https://api.backant.app)\nEnvironment: prod")
        }
    }

    private func commitRename(_ account: AccountOverview) {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        vm.renameAccount(account, to: trimmed)
        renamingAccount = nil
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BackantAppIconView(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Backant")
                        .font(.system(size: 15, weight: .bold))
                    if let cli = vm.snapshot?.cli {
                        Text(cli.isInstalled ? "CLI v\(cli.installedVersion ?? "—")" : "CLI not installed")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(cli.isInstalled ? .secondary : .orange)
                    } else {
                        Text("Loading…")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)

            List(SidebarSection.allCases, selection: $vm.selectedSection) { section in
                HStack(spacing: 8) {
                    Image(systemName: section.systemImage)
                        .frame(width: 16)
                    Text(section.rawValue)
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    if let badge = sidebarBadge(for: section) {
                        Text(badge.text)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(badge.isAlert ? .white : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(badge.isAlert ? Color.orange : Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                    }
                }
                .padding(.vertical, 2)
                .tag(section)
            }
            .listStyle(.sidebar)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    vm.scanFolderWithPanel()
                } label: {
                    Label("Scan Folder…", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                HStack {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { vm.launchAtLogin },
                        set: { _ in vm.toggleLaunchAtLogin() }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    Spacer()
                }

                HStack {
                    Toggle("Auto-update CLI & AI", isOn: Binding(
                        get: { vm.autoUpdateCliAndSkills },
                        set: { _ in vm.toggleAutoUpdateCliAndSkills() }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    Spacer()
                }
            }
            .padding(12)
        }
    }

    private func sidebarBadge(for section: SidebarSection) -> (text: String, isAlert: Bool)? {
        switch section {
        case .projects:
            if vm.badgeCount > 0 { return (String(vm.badgeCount), true) }
            let n = vm.snapshot?.projects.count ?? 0
            return n > 0 ? (String(n), false) : nil
        case .accounts:
            let n = vm.snapshot?.accounts.count ?? 0
            return n > 0 ? (String(n), false) : nil
        case .settings:
            if let cli = vm.snapshot?.cli {
                if !cli.isInstalled { return ("!", true) }
                if cli.updateAvailable { return ("NEW", true) }
            }
            if let ai = vm.snapshot?.aiAgents, !ai.allCurrent {
                return ("SYNC", true)
            }
            return nil
        }
    }

    // MARK: - Detail Router

    @ViewBuilder
    private var detailContent: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let loadErr = vm.snapshot?.loadError {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text(loadErr)
                                .font(.system(size: 12))
                                .foregroundColor(.primary)
                            Spacer()
                            Button("Update CLI") { vm.installOrUpgradeCli() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        .padding(12)
                        .background(Color.orange.opacity(0.1))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.3), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    switch vm.selectedSection {
                    case .projects:
                        projectsView
                    case .accounts:
                        accountsView
                    case .settings:
                        cliRuntimeView
                    }
                }
                .padding(22)
            }
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.selectedSection.rawValue)
                    .font(.system(size: 18, weight: .bold))
                if let date = vm.snapshot?.generatedAt {
                    Text("Synced via Backant CLI · \(date.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            if vm.selectedSection == .projects {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    TextField("Search…", text: $vm.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 190)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            Button {
                vm.openLogin(target: .cloud)
            } label: {
                Label("Add Account", systemImage: "person.badge.plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                Task { await vm.refresh(forceNpmCheck: true) }
            } label: {
                if vm.isRefreshing {
                    ProgressView().controlSize(.mini).frame(width: 14, height: 14)
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(vm.isRefreshing)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: - 1. Overview

    private var overviewView: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !vm.isOnboardingComplete {
                quickSetupCard
            }

            if !vm.activeAlerts.isEmpty {
                alertsSection
            }

            // Stack summary cards
            VStack(alignment: .leading, spacing: 8) {
                Text("Environments & Active Accounts")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
                HStack(spacing: 12) {
                    ForEach(vm.snapshot?.targets ?? []) { target in
                        targetSummaryCard(target)
                    }
                }
            }

            // Quick stats
            HStack(spacing: 12) {
                statTile("Local Projects", value: String(vm.snapshot?.projects.count ?? 0), icon: "folder.fill", color: .indigo) {
                    vm.selectedSection = .projects
                }
                statTile("Remote Servers", value: String(vm.snapshot?.remoteServers.count ?? 0), icon: "server.rack", color: .green) {
                    vm.selectedSection = .projects
                }
                statTile(
                    "AI Agents",
                    value: vm.snapshot?.aiAgents.map { "\($0.installedCount)/\($0.totalCount)" } ?? "—",
                    icon: "sparkles",
                    color: (vm.snapshot?.aiAgents?.allCurrent == true) ? .green : .orange
                ) {
                    vm.selectedSection = .settings
                }
                statTile("Accounts", value: String(vm.snapshot?.accounts.count ?? 0), icon: "person.2.fill", color: .purple) {
                    vm.selectedSection = .accounts
                }
            }

            // Active ports quick list
            if let procs = vm.snapshot?.runningProcesses, !procs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Live Dev Servers")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)
                    ForEach(procs) { proc in
                        processCard(proc)
                    }
                }
            }
        }
    }

    private func targetSummaryCard(_ target: TargetOverview) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                PillBadge(text: target.kind.shortLabel, color: targetColor(target.kind))
                if let label = target.activeAccountLabel {
                    PillBadge(text: label, color: .indigo)
                }
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(statusColor(target.status)).frame(width: 7, height: 7)
                    Text(statusLabel(target.status))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(statusColor(target.status))
                }
            }

            Text(target.email ?? (target.loggedIn ? "Signed-in account" : "Not signed in"))
                .font(.system(size: 13.5, weight: .bold))
                .lineLimit(1)
                .truncationMode(.middle)

            Text(target.apiUrl)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.secondary)

            if let detail = target.statusDetail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundColor(target.status == .degraded || target.status == .expired ? .red : .secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                Button("Dashboard ↗") { vm.openUrl(target.dashboardUrl) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                if !target.loggedIn {
                    Button("Sign In") { vm.openLogin(target: target.kind) }
                        .buttonStyle(.borderedProminent)
                        .tint(.indigo)
                        .controlSize(.small)
                }

                Spacer()

                if target.status == .online {
                    Text("\(String(target.serverCount)) server(s)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private func statTile(_ title: String, value: String, icon: String, color: Color, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(color)
                    .frame(width: 32, height: 32)
                    .background(color.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(value)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Projects

    private var filteredProjects: [LocalProjectInfo] {
        let all = vm.snapshot?.projects ?? []
        let q = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { proj in
            let links = proj.targets.map { "\($0.targetLabel) \($0.serverId ?? "") \($0.email ?? "") \($0.accountLabel ?? "")" }.joined(separator: " ")
            return "\(proj.name) \(proj.path) \(links)".lowercased().contains(q)
        }
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(vm.activeAlerts) { alert in
                HStack(spacing: 10) {
                    Image(systemName: severityIcon(alert.severity))
                        .foregroundColor(severityColor(alert.severity))
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(alert.title).font(.system(size: 13, weight: .semibold))
                        Text(alert.subtitle).font(.system(size: 11.5)).foregroundColor(.secondary)
                    }
                    Spacer()
                    if alert.id.hasPrefix("expired-"),
                       let accId = Optional(String(alert.id.dropFirst("expired-".count))),
                       let expiredAccount = vm.snapshot?.accounts.first(where: { $0.id == accId }) {
                        Button("Sign Out") {
                            vm.logoutAccount(expiredAccount)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if let title = alert.actionTitle, let action = alert.action {
                        Button(title) { vm.handleAlertAction(action) }
                            .buttonStyle(.borderedProminent)
                            .tint(severityColor(alert.severity))
                            .controlSize(.small)
                    }
                    Button {
                        vm.dismissAlert(alert.id)
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }
                .padding(12)
                .background(severityColor(alert.severity).opacity(0.09))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(severityColor(alert.severity).opacity(0.25), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var unlinkedRemoteServers: [RemoteServerInfo] {
        (vm.snapshot?.remoteServers ?? []).filter { $0.localProjectPath == nil }
    }

    private var projectsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !vm.activeAlerts.isEmpty {
                alertsSection
            }
            if filteredProjects.isEmpty {
                emptyPlaceholder("No Backant projects found.\nClick “Scan Folder…” in the sidebar to discover local projects.")
            } else {
                ForEach(filteredProjects) { proj in
                    projectCard(proj)
                }
            }
            if !unlinkedRemoteServers.isEmpty {
                DisclosureGroup("Remote-only servers (\(String(unlinkedRemoteServers.count)))") {
                    VStack(spacing: 8) {
                        ForEach(unlinkedRemoteServers) { srv in
                            HStack(spacing: 10) {
                                PillBadge(text: srv.targetKind.shortLabel, color: targetColor(srv.targetKind))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(srv.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(srv.id)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Dashboard ↗") { vm.openUrl(srv.detailsUrl) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("\(srv.targetKind.studioButtonLabel) ↗") { vm.openUrl(srv.studioUrl) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            .padding(9)
                            .background(Color.primary.opacity(0.03))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func activeBadgeColor(_ proj: LocalProjectInfo) -> Color {
        guard let target = proj.effectiveActiveTarget else { return .secondary }
        switch target {
        case .cloud: return .indigo
        case .staging: return .orange
        case .local: return proj.runningProcesses.isEmpty ? .secondary : .green
        case .custom: return .purple
        }
    }

    private func projectCard(_ proj: LocalProjectInfo) -> some View {
        let isHighlighted = vm.selectedProjectPath == proj.path
        let isExpanded = expandedProjectPath == proj.path
        let isBusy = vm.busyProjectPaths.contains(proj.path)

        return VStack(alignment: .leading, spacing: 0) {
            // Collapsed single-line header (always visible, zero clutter)
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text(proj.name)
                        .font(.system(size: 14, weight: .semibold))
                    if let proc = proj.runningProcesses.first {
                        Button {
                            vm.openUrl(proc.localhostUrl)
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(Color.green).frame(width: 6, height: 6)
                                Text(":\(proc.portText)")
                            }
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                PillBadge(text: proj.activeBadgeText, color: activeBadgeColor(proj))

                if let activeStudio = proj.activeTargetLink?.studioUrl {
                    Button("Studio ↗") {
                        vm.openUrl(activeStudio)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        expandedProjectPath = isExpanded ? nil : proj.path
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expandedProjectPath = isExpanded ? nil : proj.path
                }
            }

            // Expanded detail panel (only 1 project open at a time)
            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    Divider().padding(.top, 10)

                    HStack(alignment: .center, spacing: 8) {
                        Text(proj.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Validate") {
                            vm.validateProject(proj.path)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isBusy)

                        Menu("Push") {
                            Button("Push to Staging (dev)") {
                                vm.pushProject(proj.path, target: .staging, env: "dev")
                            }
                            Button("Push to Cloud (dev)") {
                                vm.pushProject(proj.path, target: .cloud, env: "dev")
                            }
                            Divider()
                            Button("Push to Cloud (prod)…") {
                                confirmProdPushProject = proj
                            }
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                        .disabled(isBusy)

                        Menu {
                            Button("Start Dev Mode (backant dev)") { vm.openDevModeInTerminal(proj.path) }
                            Button("Open in Terminal") { vm.openInTerminal(proj.path) }
                            Button("Reveal in Finder") { vm.openInFinder(proj.path) }
                            Button("Copy Path") { vm.copyToClipboard(proj.path, label: "Path") }
                            Divider()
                            Button("Remove from List", role: .destructive) { vm.removeProject(proj.path) }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        if proj.authEnabled {
                            PillBadge(text: "auth: \(proj.authTemplate ?? "on")", color: .green)
                        }
                        countChip("\(String(proj.counts.routes)) routes")
                        countChip("\(String(proj.counts.models)) models")
                        countChip("\(String(proj.counts.flows)) flows")
                        countChip("\(String(proj.counts.jobs)) jobs")
                        countChip("\(String(proj.counts.services)) services")
                    }

                    if proj.targets.isEmpty {
                        Text("Not linked to Cloud or Staging yet. Use the Push menu above to deploy.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    } else {
                        VStack(spacing: 7) {
                            ForEach(proj.targets) { link in
                                let isActive = proj.effectiveActiveTarget == link.targetKind
                                HStack(spacing: 10) {
                                    PillBadge(text: link.targetKind.shortLabel, color: targetColor(link.targetKind))

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(link.email ?? link.targetLabel)
                                                .font(.system(size: 12, weight: .semibold))
                                            Text("env: \(link.env)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundColor(.secondary)
                                            if isActive {
                                                PillBadge(text: "ACTIVE", color: .green)
                                            }
                                            if link.pinnedAccountMissing {
                                                PillBadge(text: "ACCOUNT SIGNED OUT", color: .red)
                                            }
                                        }
                                        if let sid = link.serverId {
                                            Text(sid)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundColor(.secondary)
                                        }
                                    }

                                    Spacer()

                                    if !isActive {
                                        Button("Set Active") {
                                            vm.setActiveTarget(projectPath: proj.path, target: link.targetKind, env: link.env)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    if let sid = link.serverId {
                                        Button {
                                            vm.copyToClipboard(sid, label: "Server ID")
                                        } label: {
                                            Label("Copy ID", systemImage: "doc.on.doc")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    if let details = link.detailsUrl {
                                        Button("Dashboard ↗") {
                                            vm.openUrl(details)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                }
                                .padding(9)
                                .background(
                                    isActive
                                        ? Color.green.opacity(0.06)
                                        : (link.pinnedAccountMissing ? Color.red.opacity(0.08) : Color.primary.opacity(0.035))
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }

            if isBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Running Backant CLI command…")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            } else if let out = vm.actionOutputs[proj.path] {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(out.title) — \(out.ok ? "Success" : "Failed")")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(out.ok ? .green : .red)
                        Spacer()
                        Button("Clear") { vm.actionOutputs.removeValue(forKey: proj.path) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    Text(out.text)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background((out.ok ? Color.green : Color.red).opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke((out.ok ? Color.green : Color.red).opacity(0.22), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isHighlighted ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isHighlighted ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func countChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - 3. Remote Servers

    private var remoteServersView: some View {
        let all = vm.snapshot?.remoteServers ?? []
        let q = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = all.filter { srv in
            if let f = vm.serverTargetFilter, srv.targetKind != f { return false }
            if q.isEmpty { return true }
            return "\(srv.name) \(srv.id) \(srv.targetLabel) \(srv.email ?? "") \(srv.accountLabel ?? "")".lowercased().contains(q)
        }

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                filterButton("All", selected: vm.serverTargetFilter == nil) { vm.serverTargetFilter = nil }
                filterButton("Cloud (Prod)", selected: vm.serverTargetFilter == .cloud) { vm.serverTargetFilter = .cloud }
                filterButton("Staging", selected: vm.serverTargetFilter == .staging) { vm.serverTargetFilter = .staging }
                filterButton("Local", selected: vm.serverTargetFilter == .local) { vm.serverTargetFilter = .local }
                Spacer()
            }

            if filtered.isEmpty {
                emptyPlaceholder("No remote servers returned. Check Accounts & Stacks to verify API connectivity.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 12)], spacing: 12) {
                    ForEach(filtered) { srv in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(srv.name)
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                Spacer()
                                PillBadge(text: srv.targetKind.shortLabel, color: targetColor(srv.targetKind))
                            }
                            Text(srv.id)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                            HStack(spacing: 6) {
                                if let accLabel = srv.accountLabel {
                                    PillBadge(text: accLabel, color: .indigo)
                                }
                                Text(srv.email ?? srv.ownerId ?? "—")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            if let localPath = srv.localProjectPath {
                                Text("Local: \(localPath)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(.green)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            HStack(spacing: 6) {
                                Button("Copy ID") { vm.copyToClipboard(srv.id, label: "Server ID") }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("Dashboard ↗") { vm.openUrl(srv.detailsUrl) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Spacer()
                                Button("\(srv.targetKind.studioButtonLabel) ↗") { vm.openUrl(srv.studioUrl) }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.indigo)
                                    .controlSize(.small)
                            }
                            .padding(.top, 4)
                        }
                        .padding(14)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                }
            }
        }
    }

    private func filterButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .tint(selected ? .accentColor : .secondary)
            .controlSize(.small)
    }

    // MARK: - 4. CLI & Runtime

    private var cliRuntimeView: some View {
        let cli = vm.snapshot?.cli
        let procs = vm.snapshot?.runningProcesses ?? []

        return VStack(alignment: .leading, spacing: 18) {
            // Backant CLI Card
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Backant CLI")
                                .font(.system(size: 15, weight: .bold))
                            if let cli = cli {
                                PillBadge(
                                    text: cli.isInstalled ? "Installed" : "Not Installed",
                                    color: cli.isInstalled ? .green : .orange
                                )
                            }
                        }
                        Text("Shared execution & authentication engine for Desktop, Terminal, Cursor, and Claude Code.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()

                    if let cli = cli {
                        if !cli.isInstalled {
                            Button {
                                vm.installOrUpgradeCli()
                            } label: {
                                if vm.isUpgradingCli {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Install CLI", systemImage: "arrow.down.circle.fill")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.indigo)
                            .disabled(vm.isUpgradingCli)
                        } else if cli.updateAvailable, let latest = cli.latestVersion {
                            Button {
                                vm.installOrUpgradeCli()
                            } label: {
                                if vm.isUpgradingCli {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Update to v\(latest)", systemImage: "arrow.down.circle.fill")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.indigo)
                            .disabled(vm.isUpgradingCli)
                        } else {
                            Button {
                                vm.installOrUpgradeCli()
                            } label: {
                                Text(vm.isUpgradingCli ? "Updating…" : "Reinstall / Update CLI")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(vm.isUpgradingCli)
                        }
                    }
                }

                Divider()

                // Version grid
                HStack(spacing: 16) {
                    cliMetaBox("Current Version", value: cli?.installedVersion.map { "v\($0)" } ?? "—")
                    cliMetaBox("Latest Version", value: cli?.latestVersion.map { "v\($0)" } ?? "—")
                    cliMetaBox("Credential Store", value: cli?.credentialStore == "macos-keychain" ? "macOS Keychain" : (cli?.credentialStore ?? "—"))
                    cliMetaBox("Node.js", value: cli?.nodeVersion ?? "—")
                }

                if let cli = cli, cli.updateAvailable, let latest = cli.latestVersion {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundColor(.indigo)
                        Text("Update available: v\(cli.installedVersion ?? "?") → v\(latest)")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.indigo.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                // Runtime diagnostics paths (collapsed by default)
                DisclosureGroup("Runtime Diagnostics") {
                    VStack(alignment: .leading, spacing: 6) {
                        diagnosticRow("backant binary", value: cli?.binaryPath ?? "Not found in PATH")
                        diagnosticRow("node", value: cli?.nodePath ?? "Not found")
                        diagnosticRow("npm", value: cli?.npmPath ?? "Not found")
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

                if let log = vm.cliInstallLog {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(log.ok ? "CLI Install / Update Succeeded" : "CLI Install / Update Failed")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(log.ok ? .green : .red)
                            Spacer()
                            Button("Clear") { vm.cliInstallLog = nil }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        if !log.text.isEmpty {
                            Text(log.text)
                                .font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(8)
                        }
                    }
                    .padding(10)
                    .background((log.ok ? Color.green : Color.red).opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // AI Coding Agents Global Skill Integration
            aiAgentsCard

            // Running Local Ports Section
            VStack(alignment: .leading, spacing: 10) {
                Text("Running Local Dev Servers (\(String(procs.count)))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
                if procs.isEmpty {
                    emptyPlaceholder("No local Node, Vite, Next.js, or Backant dev servers detected.")
                } else {
                    ForEach(procs) { proc in
                        processCard(proc)
                    }
                }
            }
        }
    }

    private func cliMetaBox(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func diagnosticRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
        }
    }

    private func processCard(_ proc: RunningProcessInfo) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    PillBadge(text: ":\(proc.portText)", color: .blue)
                    Text(proc.label)
                        .font(.system(size: 13, weight: .bold))
                    if let name = proc.matchedProjectName {
                        PillBadge(text: name, color: .green)
                    }
                    Text("PID \(String(proc.pid))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Text(proc.cwd ?? proc.command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Open :\(proc.portText) ↗") {
                vm.openUrl(proc.localhostUrl)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .controlSize(.small)

            Button("Stop") {
                vm.stopProcess(proc)
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .controlSize(.small)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    // MARK: - 5. Accounts & Stacks

    private var accountsView: some View {
        let targets = vm.snapshot?.targets ?? []
        let allAccounts = vm.snapshot?.accounts ?? []

        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connected Accounts")
                        .font(.system(size: 14, weight: .bold))
                    Text("Switch active accounts across Cloud, Staging, or Local. Credentials are stored in macOS Keychain and shared with Backant CLI.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    vm.openLogin(target: .cloud)
                } label: {
                    Label("Add Account", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.small)
            }

            ForEach(targets) { target in
                let stackAccounts = allAccounts.filter { $0.targetRaw == target.id }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        PillBadge(text: target.kind.shortLabel, color: targetColor(target.kind))
                        Text(target.label)
                            .font(.system(size: 13.5, weight: .bold))
                        Text(target.apiUrl)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Dashboard ↗") { vm.openUrl(target.dashboardUrl) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("+ Add") { vm.openLogin(target: target.kind) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }

                    if stackAccounts.isEmpty {
                        HStack {
                            Text("No account signed in on \(target.label).")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Sign in via Browser") {
                                vm.openLogin(target: target.kind)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.indigo)
                            .controlSize(.small)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        ForEach(stackAccounts) { acc in
                            accountRowCard(acc)
                        }
                    }
                }
                .padding(15)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func accountRowCard(_ acc: AccountOverview) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((acc.isActive ? Color.indigo : Color.secondary).opacity(0.15))
                    .frame(width: 34, height: 34)
                Text(String(acc.label.prefix(1)).uppercased())
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(acc.isActive ? .indigo : .secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(acc.label)
                        .font(.system(size: 13.5, weight: .bold))
                    if acc.isActive {
                        PillBadge(text: "ACTIVE", color: .green)
                    } else {
                        PillBadge(text: "AVAILABLE", color: .secondary)
                    }
                    HStack(spacing: 4) {
                        Circle().fill(statusColor(acc.status)).frame(width: 6, height: 6)
                        Text(statusLabel(acc.status))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(statusColor(acc.status))
                    }
                }
                HStack(spacing: 8) {
                    Text(acc.email ?? (acc.userId.map { "user \($0.prefix(10))…" } ?? acc.id))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    Text("·")
                        .foregroundColor(.secondary)
                    Text(acc.storage == "macos-keychain" ? "Keychain" : acc.storage)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.secondary)
                    if acc.status == .online {
                        Text("· \(String(acc.serverCount)) server(s)")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
                if let detail = acc.statusDetail {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundColor(acc.status == .expired || acc.status == .degraded ? .red : .secondary)
                }
            }

            Spacer()

            if !acc.isActive {
                Button("Switch Account") {
                    vm.switchAccount(acc)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.small)
                .disabled(vm.isSwitchingAccountId != nil)
            }

            if acc.status == .expired {
                Button("Re-auth") {
                    vm.openLogin(target: acc.targetKind)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }

            Menu {
                Button("Rename Label…") {
                    renameDraft = acc.label
                    renamingAccount = acc
                }
                if let uid = acc.userId {
                    Button("Copy User ID") { vm.copyToClipboard(uid, label: "User ID") }
                }
                Button("Copy Account ID") { vm.copyToClipboard(acc.id, label: "Account ID") }
                Divider()
                Button("Sign Out", role: .destructive) {
                    vm.logoutAccount(acc)
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
        }
        .padding(11)
        .background(acc.isActive ? Color.indigo.opacity(0.06) : Color.primary.opacity(0.03))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(acc.isActive ? Color.indigo.opacity(0.28) : Color.primary.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    // MARK: - Guided Quick Setup & AI Coding Agents

    private var quickSetupCard: some View {
        let cliInstalled = vm.snapshot?.cli.isInstalled ?? false
        let signedIn = !(vm.snapshot?.accounts.isEmpty ?? true)
        let aiSummary = vm.snapshot?.aiAgents
        let aiReady = aiSummary?.allCurrent == true
        let completedSteps = (cliInstalled ? 1 : 0) + (signedIn ? 1 : 0) + (aiReady ? 1 : 0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Get Started with Backant")
                        .font(.system(size: 14, weight: .bold))
                    Text("Complete these 3 steps once — then any AI coding agent knows Backant in every new folder.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                PillBadge(text: "\(completedSteps)/3 Ready", color: completedSteps == 3 ? .green : .indigo)
            }

            Divider()

            setupStepRow(
                step: 1,
                done: cliInstalled,
                title: "Install Backant CLI",
                subtitle: cliInstalled
                    ? "Installed v\(vm.snapshot?.cli.installedVersion ?? "—") (automatically syncs AI skills on update)"
                    : "Installs backant-cli globally via npm and configures AI agent skills.",
                actionTitle: vm.isUpgradingCli ? "Installing…" : "Install CLI",
                disabled: vm.isUpgradingCli
            ) {
                vm.installOrUpgradeCli()
            }

            setupStepRow(
                step: 2,
                done: signedIn,
                title: "Sign In to Backant",
                subtitle: signedIn
                    ? "Signed in as \(vm.primaryActiveAccount?.email ?? vm.primaryActiveAccount?.label ?? "Active Account") (macOS Keychain)"
                    : "Authenticate via browser OAuth 2.1 + PKCE so Desktop, CLI, and AI agents share your session.",
                actionTitle: "Sign In",
                disabled: !cliInstalled
            ) {
                vm.openLogin(target: .cloud)
            }

            setupStepRow(
                step: 3,
                done: aiReady,
                title: "Connect AI Coding Agents",
                subtitle: aiReady
                    ? "Claude Code, Cursor, Antigravity, and Codex skills synced (\(aiSummary?.installedCount ?? 4)/\(aiSummary?.totalCount ?? 4))"
                    : "Installs the global Backant skill for Claude Code, Cursor, Antigravity, and Codex.",
                actionTitle: vm.isSyncingAiAgents ? "Connecting…" : "Connect AI Agents",
                disabled: !cliInstalled || vm.isSyncingAiAgents
            ) {
                vm.syncGlobalAiAgents()
            }
        }
        .padding(16)
        .background(Color.indigo.opacity(0.06))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.indigo.opacity(0.25), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func setupStepRow(
        step: Int,
        done: Bool,
        title: String,
        subtitle: String,
        actionTitle: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(done ? Color.green.opacity(0.16) : Color.indigo.opacity(0.14))
                    .frame(width: 24, height: 24)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.green)
                } else {
                    Text("\(step)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.indigo)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            Spacer()
            if done {
                PillBadge(text: "Done", color: .green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                    .controlSize(.small)
                    .disabled(disabled)
            }
        }
    }

    private var aiAgentsCard: some View {
        let aiSummary = vm.snapshot?.aiAgents
        let cliInstalled = vm.snapshot?.cli.isInstalled ?? false

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("AI Coding Agents (Global Skill)")
                            .font(.system(size: 14, weight: .bold))
                        if let ai = aiSummary {
                            PillBadge(
                                text: ai.allCurrent ? "\(ai.installedCount)/\(ai.totalCount) Connected" : "\(ai.installedCount)/\(ai.totalCount) Synced",
                                color: ai.allCurrent ? .green : .orange
                            )
                        }
                    }
                    Text("Tell Claude Code, Cursor, Antigravity, or Codex \"use Backant\" in any empty folder — they know the full CLI and schemas automatically.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    vm.copyToClipboard(vm.aiStarterPrompt, label: "AI Starter Prompt")
                } label: {
                    Label("Copy Prompt", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    vm.syncGlobalAiAgents()
                } label: {
                    if vm.isSyncingAiAgents {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(
                            (aiSummary?.allCurrent == true) ? "Re-sync Agents" : "Connect All Agents",
                            systemImage: "sparkles"
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint((aiSummary?.allCurrent == true) ? .green : .indigo)
                .controlSize(.small)
                .disabled(!cliInstalled || vm.isSyncingAiAgents)
            }

            Divider()

            if let agents = aiSummary?.agents, !agents.isEmpty {
                VStack(spacing: 6) {
                    ForEach(agents) { agent in
                        HStack(spacing: 10) {
                            Image(systemName: agent.installed ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundColor(agent.installed ? (agent.upToDate ? .green : .orange) : .secondary)
                                .font(.system(size: 13))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(agent.name)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(agent.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if !agent.installed {
                                PillBadge(text: "Not Installed", color: .secondary)
                            } else if agent.upToDate {
                                PillBadge(text: "v\(agent.version ?? "—")", color: .green)
                            } else if agent.modified {
                                PillBadge(text: "Custom", color: .orange)
                            } else {
                                PillBadge(text: "Update Ready", color: .orange)
                            }
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 9)
                        .background(Color.primary.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            } else {
                Text(cliInstalled ? "Update Backant CLI to v0.5.0+ to inspect and sync global AI coding agent skills." : "Install Backant CLI above to enable 1-click AI coding agent integration.")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }

            if let log = vm.aiAgentSyncLog {
                HStack(spacing: 6) {
                    Image(systemName: log.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(log.ok ? .green : .red)
                    Text(log.text)
                        .font(.system(size: 11))
                        .foregroundColor(log.ok ? .green : .red)
                    Spacer()
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func emptyPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 11))
    }
}
