import AIAdvisor
import LumiCoreFoundation
import SmartClean
import SwiftUI

struct SmartCleanHomeView: View {
    @Bindable var viewModel: SmartCleanViewModel
    let hasFullDiskAccess: Bool
    let onOpenPermissions: () -> Void

    var body: some View {
        Group {
            if let report = viewModel.lastReport {
                CleanReportCardView(
                    report: report,
                    cumulativeFreedBytes: viewModel.cumulativeFreedBytes,
                    onScanAgain: {
                        Task { await viewModel.scanAll() }
                    }
                )
            } else if viewModel.isCleaning {
                cleaningProgressView
            } else if let result = viewModel.scanResult {
                scanResultsView(result: result)
            } else {
                landingView
            }
        }
        .task {
            await viewModel.loadInitialStats()
        }
    }

    private var landingView: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "sparkles")
                .font(.system(size: 56))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("LumiCleaner 一键智能清理")
                    .font(.largeTitle.bold())
                Text("综合扫描历史卸载残留、自动更新包、微信/飞书/音乐/AI 软件缓存与过期安装包")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 16) {
                statPill(
                    title: "磁盘可用空间",
                    value: ByteCountFormatter.string(fromByteCount: viewModel.diskAvailableBytes, countStyle: .file),
                    icon: "internaldrive"
                )
                statPill(
                    title: "累计已释放空间",
                    value: ByteCountFormatter.string(fromByteCount: viewModel.cumulativeFreedBytes, countStyle: .file),
                    icon: "leaf.fill"
                )
            }

            if !hasFullDiskAccess {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.orange)
                    Text("尚未授予完整磁盘访问权限，建议先授权以获得完整扫描结果。")
                        .font(.callout)
                    Button("去授权", action: onOpenPermissions)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(12)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }

            Button {
                Task { await viewModel.scanAll() }
            } label: {
                if viewModel.isScanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在高速并发扫描 Mac...")
                    }
                    .frame(width: 220)
                } else {
                    Label("开始一键综合扫描", systemImage: "magnifyingglass")
                        .frame(width: 220)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.isScanning)

            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cleaningProgressView: some View {
        VStack(spacing: 18) {
            ProgressView(value: viewModel.cleanProgressFraction)
                .frame(width: 380)

            Text(viewModel.isPaused ? "清理已暂停" : "正在安全清理选中项（移入废纸篓）...")
                .font(.headline)

            Text(viewModel.currentCleaningItemName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 12) {
                Button {
                    viewModel.togglePauseCleaning()
                } label: {
                    Label(
                        viewModel.isPaused ? "继续清理" : "暂停",
                        systemImage: viewModel.isPaused ? "play.fill" : "pause.fill"
                    )
                }
                .buttonStyle(.borderedProminent)

                Button(role: .destructive) {
                    viewModel.stopCleaning()
                } label: {
                    Label("停止剩余项", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scanResultsView(result: SmartCleanScanResult) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("综合扫描完成（耗时 \(String(format: "%.1f", result.durationSeconds)) 秒）")
                            .font(.title3.bold())
                        Text("共发现 \(ByteCountFormatter.string(fromByteCount: result.totalDiscoverableBytes, countStyle: .file))，已为您自动勾选高安全项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    AIBatchActionButton(
                        title: "AI 批量评估",
                        isAnalyzing: viewModel.isAnalyzingAI,
                        isDisabled: result.allItems.isEmpty,
                        aiSettings: viewModel.aiSettings,
                        onRunAI: { Task { await viewModel.analyzeWithAI() } },
                        onRunLocalRuleFallback: { Task { await viewModel.analyzeWithAI() } }
                    )

                    SpinningRefreshButton(isScanning: viewModel.isScanning) {
                        Task { await viewModel.scanAll() }
                    }
                }

                HStack(spacing: 10) {
                    Button("全选") { viewModel.selectAll() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("反选") { viewModel.invertSelection() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("仅选高安全项") { viewModel.selectSafeDefaults() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                    Spacer()

                    Picker("排序", selection: $viewModel.sortOption) {
                        ForEach(SmartCleanSortOption.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .frame(width: 190)
                }
            }
            .padding(16)

            Divider()

            if let message = viewModel.statusBannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.statusBannerIsError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .foregroundStyle(viewModel.statusBannerIsError ? .orange : .blue)
                    Text(message).font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background((viewModel.statusBannerIsError ? Color.orange : Color.blue).opacity(0.1))
                Divider()
            }

            if viewModel.sortedSections.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)
                    Text("你的 Mac 非常干净，未发现明显可清理项目！")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.sortedSections) { section in
                        Section {
                            ForEach(section.items) { item in
                                HStack(spacing: 10) {
                                    Toggle("", isOn: Binding(
                                        get: { viewModel.selectedIDs.contains(item.id) },
                                        set: { checked in
                                            if checked { viewModel.selectedIDs.insert(item.id) }
                                            else { viewModel.selectedIDs.remove(item.id) }
                                        }
                                    ))
                                    .labelsHidden()

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.displayName)
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(1)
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
                                }
                            }
                        } header: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(section.bucket.title).font(.headline)
                                    Text(section.bucket.subtitle).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("切换本组全选") {
                                    viewModel.toggleSection(section)
                                }
                                .buttonStyle(.plain)
                                .font(.caption2)
                                .foregroundStyle(.tint)
                                .padding(.trailing, 8)

                                Text(ByteCountFormatter.string(fromByteCount: section.totalBytes, countStyle: .file))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(viewModel.selectedIDs.count) 项")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("预计释放 \(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedBytes, countStyle: .file))")
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                Button {
                    Task { await viewModel.executeOneClickClean() }
                } label: {
                    Label("一键安全清理", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.selectedIDs.isEmpty)
            }
            .padding(16)
        }
    }

    private func statPill(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.headline.monospacedDigit())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}
