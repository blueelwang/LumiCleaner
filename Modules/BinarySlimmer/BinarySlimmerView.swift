import AIAdvisor
import AppKit
import BinarySlimmer
import SwiftUI

struct BinarySlimmerView: View {
    @Bindable var viewModel: BinarySlimmerViewModel
    @State private var activePopoverID: String?
    @State private var showRiskConfirmation: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if viewModel.isSlimming {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(viewModel.slimmingProgressText.isEmpty ? "正在执行架构裁剪与重签名..." : viewModel.slimmingProgressText)
                        .font(.callout.weight(.medium))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.blue.opacity(0.12))
                Divider()
            } else if let message = viewModel.bannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(viewModel.bannerIsError ? .orange : .green)
                    Text(message)
                        .font(.callout)
                        .textSelection(.enabled)
                    Spacer()
                    if viewModel.bannerIsError && message.contains("App 管理") {
                        Button("打开 App 管理设置") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("定位本应用") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background((viewModel.bannerIsError ? Color.orange : Color.green).opacity(0.12))
                Divider()
            }

            if viewModel.isScanning && viewModel.candidates.isEmpty {
                ProgressView("正在解析应用 Mach-O 二进制架构切片...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.candidates.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("所有符合条件的应用均已是单架构或已完成瘦身")
                        .font(.headline)
                    Text("Mac App Store 与系统受保护应用已自动排除，已瘦身应用在升级前不会重复提示。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SpinningRefreshButton(title: "重新检测", isScanning: viewModel.isScanning) {
                        Task { await viewModel.scan() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.candidates) { candidate in
                    candidateRow(candidate: candidate)
                }
                .listStyle(.inset)
            }

            Divider()
            footerBar
        }
        .sheet(isPresented: $viewModel.showHistorySheet) {
            slimmedHistorySheet
        }
        .alert("确认执行软件架构瘦身？", isPresented: $showRiskConfirmation) {
            Button("确认瘦身", role: .destructive) {
                Task { await viewModel.slimSelected() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将保留当前本机架构（\(CPUArchitecture.currentHost.rawValue)）并移除多余架构切片，预计节省 \(ByteCountFormatter.string(fromByteCount: viewModel.totalEstimatedSavingsBytes, countStyle: .file))。瘦身后会自动执行 ad-hoc 重签名；若某软件需要通过 Rosetta 加载旧架构插件，请勿勾选。")
        }
        .task {
            if viewModel.candidates.isEmpty {
                await viewModel.scan()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("软件瘦身（移除未使用 CPU 架构）")
                    .font(.title3.bold())
                Text("当前本机架构：\(CPUArchitecture.currentHost.rawValue) · 自动过滤已瘦身与 App Store 应用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Button("已瘦身历史（\(viewModel.slimmedHistory.count)）") {
                viewModel.showHistorySheet = true
            }
            .buttonStyle(.bordered)

            AIBatchActionButton(
                title: "AI 兼容性评估",
                isAnalyzing: viewModel.isAnalyzingAI,
                isDisabled: viewModel.candidates.isEmpty,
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

    private func candidateRow(candidate: SlimmingCandidate) -> some View {
        let ratioPercent = Int((candidate.savingsRatio * 100).rounded())
        return HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { viewModel.selectedIDs.contains(candidate.id) },
                set: { checked in
                    if checked { viewModel.selectedIDs.insert(candidate.id) }
                    else { viewModel.selectedIDs.remove(candidate.id) }
                }
            ))
            .labelsHidden()
            .disabled(viewModel.isSlimming)

            Image(nsImage: NSWorkspace.shared.icon(forFile: candidate.app.bundlePath))
                .resizable()
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(candidate.app.name)
                        .font(.subheadline.weight(.semibold))
                    Text(candidate.architectures.map(\.rawValue).joined(separator: " + "))
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.blue.opacity(0.14), in: Capsule())
                        .foregroundStyle(.blue)
                    if let advice = viewModel.aiAdviceByID[candidate.id] {
                        AIScoreBadge(advice: advice)
                    }
                }
                Text("当前总大小 \(ByteCountFormatter.string(fromByteCount: candidate.currentTotalBytes, countStyle: .file)) · 含 \(candidate.universalBinaryPaths.count) 个通用二进制文件")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("可省 \(ByteCountFormatter.string(fromByteCount: candidate.estimatedSavingsBytes, countStyle: .file))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.green)
                Text("节省约 \(ratioPercent)%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                activePopoverID = candidate.id
                if viewModel.aiAdviceByID[candidate.id] == nil {
                    Task { await viewModel.askAI(for: candidate) }
                }
            } label: {
                Image(systemName: "sparkles")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: Binding(
                get: { activePopoverID == candidate.id },
                set: { if !$0 { activePopoverID = nil } }
            )) {
                if let advice = viewModel.aiAdviceByID[candidate.id] {
                    AIExplainPopover(
                        title: "\(candidate.app.name) 瘦身评估",
                        advice: advice,
                        isAIConfigured: viewModel.aiSettings.isAIConfigured,
                        isRefreshing: viewModel.isAnalyzingAI,
                        onRefresh: { Task { await viewModel.askAI(for: candidate, forceRefresh: true) } },
                        onOpenAISettings: {
                            activePopoverID = nil
                            viewModel.aiSettings.openSettingsPage()
                        }
                    )
                } else {
                    ProgressView("正在评估架构瘦身兼容性...").padding(20)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var footerBar: some View {
        HStack {
            Text("已选 \(viewModel.selectedIDs.count) 个应用 · 预计节省 \(ByteCountFormatter.string(fromByteCount: viewModel.totalEstimatedSavingsBytes, countStyle: .file))")
                .font(.callout.monospacedDigit())
            Spacer()
            Button {
                showRiskConfirmation = true
            } label: {
                if viewModel.isSlimming {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("瘦身中...")
                    }
                } else {
                    Label("执行瘦身", systemImage: "scissors")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.selectedIDs.isEmpty || viewModel.isSlimming)
        }
        .padding(16)
    }

    private var slimmedHistorySheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已瘦身历史记录")
                        .font(.title3.bold())
                    Text("累计通过瘦身节省：\(ByteCountFormatter.string(fromByteCount: viewModel.totalHistoricalSavedBytes, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") {
                    viewModel.showHistorySheet = false
                }
                .buttonStyle(.borderedProminent)
            }
            Divider()
            if viewModel.slimmedHistory.isEmpty {
                Text("暂无已瘦身记录")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                List(viewModel.slimmedHistory) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(record.appName) (v\(record.shortVersion))")
                                .font(.subheadline.weight(.medium))
                            Text(record.bundleID)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("已省 \(ByteCountFormatter.string(fromByteCount: record.savedBytes, countStyle: .file))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }
                .frame(minHeight: 220)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
