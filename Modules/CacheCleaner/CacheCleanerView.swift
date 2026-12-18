import AIAdvisor
import AppKit
import CacheCleaner
import LumiCoreFoundation
import SwiftUI

struct CacheCleanerView: View {
    @Bindable var viewModel: CacheCleanerViewModel
    @State private var activePopoverID: String?

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let message = viewModel.bannerMessage {
                HStack {
                    Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(viewModel.bannerIsError ? .orange : .green)
                    Text(message).font(.callout)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background((viewModel.bannerIsError ? Color.orange : Color.green).opacity(0.12))
                Divider()
            }

            if viewModel.isScanning && viewModel.groups.isEmpty {
                ProgressView("正在扫描微信、飞书、音乐、AI Agent 与浏览器缓存...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredGroups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("当前筛选条件下未发现可清理缓存")
                        .font(.headline)
                    Button("重新扫描") {
                        Task { await viewModel.scan() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.filteredGroups) { group in
                        Section {
                            ForEach(group.items) { item in
                                cacheRow(item: item)
                            }
                        } header: {
                            HStack {
                                Text(group.appName)
                                    .font(.headline)
                                Text(group.domain.rawValue)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(.secondary.opacity(0.15), in: Capsule())
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: group.totalBytes, countStyle: .file))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            footerBar
        }
        .alert("检测到目标应用正在运行", isPresented: $viewModel.showRunningAppsAlert) {
            Button("优雅退出并清理", role: .destructive) {
                Task { await viewModel.executeClean(terminateRunningApps: true) }
            }
            Button("直接清理（跳过占用项）") {
                Task { await viewModel.executeClean(terminateRunningApps: false) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("以下软件正在运行：\(viewModel.runningConflictApps.joined(separator: "、"))。建议先优雅退出后再清理缓存，避免文件占用或索引异常。")
        }
        .task {
            if viewModel.groups.isEmpty {
                await viewModel.scan()
            }
        }
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("应用缓存专项清理")
                        .font(.title3.bold())
                    Text("不卸载软件，安全清理微信/飞书/音乐/AI Agent/浏览器缓存，严格保护聊天记录与登录态")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                AIBatchActionButton(
                    title: "AI 批量分析",
                    isAnalyzing: viewModel.isAnalyzingAI,
                    isDisabled: viewModel.filteredGroups.isEmpty,
                    aiSettings: viewModel.aiSettings,
                    onRunAI: { Task { await viewModel.analyzeVisibleWithAI() } },
                    onRunLocalRuleFallback: { Task { await viewModel.analyzeVisibleWithAI() } }
                )

                SpinningRefreshButton(isScanning: viewModel.isScanning) {
                    Task { await viewModel.scan() }
                }
            }

            HStack(spacing: 12) {
                Picker("分类", selection: $viewModel.domainFilter) {
                    Text("全部分类").tag(CacheAppDomain?.none)
                    ForEach(CacheAppDomain.allCases, id: \.self) { domain in
                        Text(domain.rawValue).tag(CacheAppDomain?.some(domain))
                    }
                }
                .frame(width: 170)

                Picker("L2 媒体保留", selection: $viewModel.retentionFilter) {
                    ForEach(L2RetentionFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(width: 180)
                .onChange(of: viewModel.retentionFilter) { _, _ in
                    Task { await viewModel.scan() }
                }

                Spacer()
            }
        }
        .padding(16)
    }

    private func cacheRow(item: CleanItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { viewModel.selectedIDs.contains(item.id) },
                set: { checked in
                    if checked { viewModel.selectedIDs.insert(item.id) }
                    else { viewModel.selectedIDs.remove(item.id) }
                }
            ))
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Text(item.safetyLevel == .safeL1 ? "L1 安全" : "L2 媒体/附件")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background((item.safetyLevel == .safeL1 ? Color.green : Color.orange).opacity(0.15), in: Capsule())
                        .foregroundStyle(item.safetyLevel == .safeL1 ? .green : .orange)
                    if let advice = viewModel.aiAdviceByID[item.id] {
                        AIScoreBadge(advice: advice)
                    }
                }
                Text(item.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Text(ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))
                .font(.caption.monospacedDigit())

            Button {
                activePopoverID = item.id
                if viewModel.aiAdviceByID[item.id] == nil {
                    Task { await viewModel.askAI(for: item) }
                }
            } label: {
                Image(systemName: "sparkles")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: Binding(
                get: { activePopoverID == item.id },
                set: { if !$0 { activePopoverID = nil } }
            )) {
                if let advice = viewModel.aiAdviceByID[item.id] {
                    AIExplainPopover(
                        title: item.displayName,
                        advice: advice,
                        isAIConfigured: viewModel.aiSettings.isAIConfigured,
                        isRefreshing: viewModel.isAnalyzingAI,
                        onRefresh: { Task { await viewModel.askAI(for: item, forceRefresh: true) } },
                        onOpenAISettings: {
                            activePopoverID = nil
                            viewModel.aiSettings.openSettingsPage()
                        }
                    )
                } else {
                    ProgressView("正在分析缓存清理影响...").padding(20)
                }
            }

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
    }

    private var footerBar: some View {
        HStack {
            Text("已选 \(viewModel.selectedIDs.count) 项 · 预计释放 \(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedBytes, countStyle: .file))")
                .font(.callout.monospacedDigit())
            Spacer()
            Button("清理选中缓存") {
                Task { await viewModel.requestCleanSelected() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.selectedIDs.isEmpty || viewModel.isCleaning)
        }
        .padding(16)
    }
}
