import AIAdvisor
import AppKit
import ArchiveCleaner
import LumiCoreFoundation
import SwiftUI

struct ArchiveCleanerView: View {
    @Bindable var viewModel: ArchiveCleanerViewModel
    @State private var activePopoverID: String?

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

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

            if viewModel.isScanning && viewModel.entries.isEmpty {
                ProgressView("正在扫描下载、桌面与文稿中的安装包和压缩包...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("未发现符合条件的安装包或压缩包（当前过滤阈值 ≥ \(viewModel.minSizeMB) MB）")
                        .font(.headline)
                    Button("重新扫描") {
                        Task { await viewModel.scan() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.filteredEntries) { entry in
                    archiveRow(entry: entry)
                }
                .listStyle(.inset)
            }

            Divider()
            footerBar
        }
        .task {
            if viewModel.entries.isEmpty {
                await viewModel.scan()
            }
        }
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("安装包与压缩包清理")
                        .font(.title3.bold())
                    Text("展示创建时间与最近使用时间，智能识别已安装软件对应的 .dmg / .pkg 安装包")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                AIBatchActionButton(
                    title: "AI 批量分析",
                    isAnalyzing: viewModel.isAnalyzingAI,
                    isDisabled: viewModel.filteredEntries.isEmpty,
                    aiSettings: viewModel.aiSettings,
                    onRunAI: { Task { await viewModel.analyzeVisibleWithAI() } },
                    onRunLocalRuleFallback: { Task { await viewModel.analyzeVisibleWithAI() } }
                )

                SpinningRefreshButton(isScanning: viewModel.isScanning) {
                    Task { await viewModel.scan() }
                }
            }

            HStack(spacing: 12) {
                Picker("类型", selection: $viewModel.kindFilter) {
                    Text("全部类型").tag(ArchiveKind?.none)
                    ForEach(ArchiveKind.allCases) { kind in
                        Text(kind.title).tag(ArchiveKind?.some(kind))
                    }
                }
                .frame(width: 130)

                Picker("排序", selection: $viewModel.sortOption) {
                    ForEach(ArchiveSortOption.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .frame(width: 200)

                Picker("最小体积", selection: $viewModel.minSizeMB) {
                    Text("全部").tag(0)
                    Text("≥ 5 MB").tag(5)
                    Text("≥ 50 MB").tag(50)
                    Text("≥ 200 MB").tag(200)
                }
                .frame(width: 120)
                .onChange(of: viewModel.minSizeMB) { _, _ in
                    Task { await viewModel.scan() }
                }

                Spacer()
            }
        }
        .padding(16)
    }

    private func archiveRow(entry: ArchiveEntry) -> some View {
        let item = entry.item
        return HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { viewModel.selectedIDs.contains(entry.id) },
                set: { checked in
                    if checked { viewModel.selectedIDs.insert(entry.id) }
                    else { viewModel.selectedIDs.remove(entry.id) }
                }
            ))
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Text(entry.kind.title)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background((entry.kind == .installer ? Color.blue : Color.purple).opacity(0.15), in: Capsule())
                        .foregroundStyle(entry.kind == .installer ? .blue : .purple)
                    if let matched = entry.matchedInstalledAppName {
                        Text("已安装 \(matched)")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.green.opacity(0.15), in: Capsule())
                            .foregroundStyle(.green)
                    }
                    if let advice = viewModel.aiAdviceByID[item.id] {
                        AIScoreBadge(advice: advice)
                    }
                }
                HStack(spacing: 12) {
                    Text("创建：\(formatDate(item.createdAt))")
                    Text("最近使用：\(formatDate(item.lastUsedAt))")
                    Text(item.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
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
                    ProgressView("正在询问 AI...").padding(20)
                }
            }

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func formatDate(_ date: Date?) -> String {
        guard let date else { return "未知" }
        return Self.dateFormatter.string(from: date)
    }

    private var footerBar: some View {
        HStack {
            Text("已选 \(viewModel.selectedIDs.count) 项 · 预计释放 \(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedBytes, countStyle: .file))")
                .font(.callout.monospacedDigit())
            Spacer()
            Button("移入废纸篓") {
                Task { await viewModel.cleanSelected() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.selectedIDs.isEmpty || viewModel.isCleaning)
        }
        .padding(16)
    }
}
