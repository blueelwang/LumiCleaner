import SwiftUI

struct MainWindowView: View {
    @Bindable var environment: AppEnvironment

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(SidebarDestination.allCases, selection: $environment.selectedDestination) { item in
                    Label(item.title, systemImage: item.systemImage)
                        .tag(item)
                }
                .listStyle(.sidebar)

                Divider()

                PermissionFooterButton(
                    permissionService: environment.permissionService,
                    action: { environment.showPermissionCenter = true }
                )
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detailView(for: environment.selectedDestination)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $environment.showOnboardingSheet) {
            OnboardingWizardView(
                permissionService: environment.permissionService,
                onFinish: { environment.completeOnboarding() },
                onOpenAISettings: {
                    environment.completeOnboarding()
                    environment.selectedDestination = .settings
                }
            )
        }
        .sheet(isPresented: $environment.showPermissionCenter) {
            PermissionCenterSheet(permissionService: environment.permissionService)
        }
        .task {
            environment.permissionService.refreshAll()
            environment.memoryViewModel.startMonitoring()
            environment.syncMenuBarVisibility(showPopoverOnEnable: false)
        }
        .onChange(of: environment.showMenuBarMonitor) { _, newValue in
            environment.syncMenuBarVisibility(showPopoverOnEnable: newValue)
        }
    }

    @ViewBuilder
    private func detailView(for destination: SidebarDestination) -> some View {
        switch destination {
        case .smartClean:
            SmartCleanHomeView(
                viewModel: environment.smartCleanViewModel,
                hasFullDiskAccess: environment.permissionService.hasFullDiskAccess,
                onOpenPermissions: { environment.showPermissionCenter = true }
            )
        case .appUninstaller:
            AppUninstallerView(viewModel: environment.appUninstallerViewModel)
        case .orphanCleaner:
            OrphanCleanerView(viewModel: environment.orphanCleanerViewModel)
        case .cacheCleaner:
            CacheCleanerView(viewModel: environment.cacheCleanerViewModel)
        case .archiveCleaner:
            ArchiveCleanerView(viewModel: environment.archiveCleanerViewModel)
        case .binarySlimmer:
            BinarySlimmerView(viewModel: environment.binarySlimmerViewModel)
        case .memoryOptimizer:
            MemoryDashboardView(
                viewModel: environment.memoryViewModel,
                showMenuBarMonitor: $environment.showMenuBarMonitor,
                onOpenPermissions: { environment.showPermissionCenter = true }
            )
        case .settings:
            AISettingsView(viewModel: environment.aiSettingsViewModel)
        }
    }
}

private struct PermissionFooterButton: View {
    let permissionService: PermissionStatusService
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(permissionService.overallStatusColor)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("权限状态中心")
                        .font(.caption.weight(.medium))
                    Text(permissionService.summaryText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

private struct ModulePlaceholderView: View {
    let destination: SidebarDestination
    let hasFullDiskAccess: Bool
    let onOpenPermissions: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: destination.systemImage)
                .font(.system(size: 44))
                .foregroundStyle(.tint)

            Text(destination.title)
                .font(.title2.weight(.semibold))

            Text(destination.subtitle)
                .font(.body)
                .foregroundStyle(.secondary)

            if !hasFullDiskAccess && destination != .settings {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.orange)
                    Text("尚未授予「完整磁盘访问权限」，部分扫描能力将受限。")
                        .font(.callout)
                    Button("去配置") {
                        onOpenPermissions()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(12)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }

            Text("模块引擎正在按计划 Phase 3–6 接入")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
    }
}
