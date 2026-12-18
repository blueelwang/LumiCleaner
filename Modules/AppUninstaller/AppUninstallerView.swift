import AIAdvisor
import AppKit
import AppUninstaller
import SwiftUI

struct AppUninstallerView: View {
    @Bindable var viewModel: AppUninstallerViewModel

    var body: some View {
        VStack(spacing: 0) {
            toolbarSection
            Divider()

            if let message = viewModel.resultBannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.resultBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(viewModel.resultBannerIsError ? .orange : .green)
                    Text(message)
                        .font(.callout)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background((viewModel.resultBannerIsError ? Color.orange : Color.green).opacity(0.12))
                Divider()
            }

            HSplitView {
                appListPane
                    .frame(minWidth: 340, idealWidth: 420)

                if let app = viewModel.selectedApp {
                    AppDetailDrawerView(viewModel: viewModel, app: app)
                        .frame(minWidth: 360)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(viewModel.isScanningApps ? "正在扫描已安装应用..." : "选择左侧应用查看关联文件与卸载选项")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task {
            await viewModel.loadAppsIfNeeded()
        }
    }

    private var toolbarSection: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索应用名 / Bundle ID / Cask...", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: 260)

            Picker("来源", selection: $viewModel.sourceFilter) {
                Text("全部来源").tag(AppInstallSource?.none)
                ForEach(AppInstallSource.allCases) { source in
                    Text(source.displayTitle).tag(AppInstallSource?.some(source))
                }
            }
            .frame(width: 120)

            Picker("排序", selection: $viewModel.sortOption) {
                ForEach(AppSortOption.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .frame(width: 170)

            Spacer()

            AIBatchActionButton(
                title: "AI 批量分析",
                isAnalyzing: viewModel.isAnalyzingAI,
                isDisabled: viewModel.filteredApps.isEmpty,
                aiSettings: viewModel.aiSettings,
                onRunAI: { Task { await viewModel.analyzeAllVisibleAppsWithAI() } },
                onRunLocalRuleFallback: { Task { await viewModel.analyzeAllVisibleAppsWithAI() } }
            )

            SpinningRefreshButton(isScanning: viewModel.isScanningApps) {
                Task { await viewModel.scanApps() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var appListPane: some View {
        Group {
            if viewModel.isScanningApps && viewModel.apps.isEmpty {
                ProgressView("正在索引 /Applications 与 Homebrew Cask...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.filteredApps, selection: Binding(
                    get: { viewModel.selectedAppID },
                    set: { newID in
                        if let newID, let app = viewModel.apps.first(where: { $0.id == newID }) {
                            Task { await viewModel.selectApp(app) }
                        }
                    }
                )) { app in
                    AppListRowView(
                        app: app,
                        advice: viewModel.aiAdviceByAppID[app.id]
                    )
                    .tag(app.id)
                }
                .listStyle(.inset)
            }
        }
    }
}

private struct AppListRowView: View {
    let app: InstalledApp
    let advice: AIItemAdvice?

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundlePath))
                .resizable()
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    sourceTag(app.installSource)
                }
                HStack(spacing: 8) {
                    Text(lastUsedText(app.lastUsedAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let advice {
                        AIScoreBadge(advice: advice)
                    }
                }
            }

            Spacer()

            Text(ByteCountFormatter.string(fromByteCount: app.bundleSizeBytes, countStyle: .file))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func sourceTag(_ source: AppInstallSource) -> some View {
        let color: Color = switch source {
        case .homebrew: .orange
        case .appStore: .blue
        case .manual: .gray
        }
        return Text(source.displayTitle)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func lastUsedText(_ date: Date?) -> String {
        guard let date else { return "最近使用：未使用 / 未知" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        return "最近使用：\(formatter.localizedString(for: date, relativeTo: Date()))"
    }
}
