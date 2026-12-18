import AIAdvisor
import AppKit
import LumiCoreFoundation
import SwiftUI

struct OrphanCleanerView: View {
    @Bindable var viewModel: OrphanCleanerViewModel
    @State private var activePopoverItemID: String?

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

            if viewModel.isScanning && viewModel.items.isEmpty {
                ProgressView("正在比对资源库孤儿残留与软件自动更新包...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("未发现明显的历史卸载残留或自动更新包")
                        .font(.headline)
                    Button("开始扫描") {
                        Task { await viewModel.scan() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.items) { item in
                    HStack(spacing: 12) {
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
                                Text(item.category == .updaterResidue ? "更新包残留" : "孤儿残留")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background((item.category == .updaterResidue ? Color.green : Color.orange).opacity(0.15), in: Capsule())
                                    .foregroundStyle(item.category == .updaterResidue ? .green : .orange)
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
                            activePopoverItemID = item.id
                            if viewModel.aiAdviceByID[item.id] == nil {
                                Task { await viewModel.askAI(for: item) }
                            }
                        } label: {
                            Image(systemName: "sparkles")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .popover(isPresented: Binding(
                            get: { activePopoverItemID == item.id },
                            set: { if !$0 { activePopoverItemID = nil } }
                        )) {
                            if let advice = viewModel.aiAdviceByID[item.id] {
                                AIExplainPopover(
                                    title: item.displayName,
                                    advice: advice,
                                    isAIConfigured: viewModel.aiSettings.isAIConfigured,
                                    isRefreshing: viewModel.isAnalyzingAI,
                                    onRefresh: { Task { await viewModel.askAI(for: item, forceRefresh: true) } },
                                    onOpenAISettings: {
                                        activePopoverItemID = nil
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
                .listStyle(.inset)
            }

            Divider()
            footerBar
        }
        .task {
            if viewModel.items.isEmpty {
                await viewModel.scan()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("历史卸载残留与更新包")
                    .font(.title3.bold())
                Text("自动识别已卸载软件遗留目录，以及 Sparkle / ShipIt / JetBrains 旧版本与 Homebrew 更新缓存")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            AIBatchActionButton(
                title: "AI 批量分析",
                isAnalyzing: viewModel.isAnalyzingAI,
                isDisabled: viewModel.items.isEmpty,
                aiSettings: viewModel.aiSettings,
                onRunAI: { Task { await viewModel.analyzeAllWithAI() } },
                onRunLocalRuleFallback: { Task { await viewModel.analyzeAllWithAI() } }
            )

            SpinningRefreshButton(isScanning: viewModel.isScanning) {
                Task { await viewModel.scan() }
            }
        }
        .padding(16)
    }

    private var footerBar: some View {
        HStack {
            Text("已选 \(viewModel.selectedIDs.count) 项 · 预计释放 \(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedBytes, countStyle: .file))")
                .font(.callout.monospacedDigit())
            Spacer()
            Button("清理选中项") {
                Task { await viewModel.cleanSelected() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.selectedIDs.isEmpty || viewModel.isCleaning)
        }
        .padding(16)
    }
}
