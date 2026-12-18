import AIAdvisor
import AppKit
import AppUninstaller
import LumiCoreFoundation
import SwiftUI

struct AppDetailDrawerView: View {
    @Bindable var viewModel: AppUninstallerViewModel
    let app: InstalledApp

    @State private var showAIExplanation: Bool = false
    @State private var showConfirmAlert: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            contentList
            Divider()
            footerActionBar
        }
        .alert("确认卸载「\(app.name)」？", isPresented: $showConfirmAlert) {
            Button("移入废纸篓（安全可恢复）", role: .destructive) {
                Task { await viewModel.uninstallSelectedApp(mode: .moveToTrash) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清理选中的应用本体与关联文件，预计释放 \(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedRemovalBytes, countStyle: .file))。")
        }
    }

    private var headerSection: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundlePath))
                .resizable()
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(app.name)
                        .font(.title3.bold())
                    Text("v\(app.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(app.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Spacer()

            Button {
                showAIExplanation = true
                if viewModel.aiAdviceByAppID[app.id] == nil {
                    Task { await viewModel.askAI(for: app) }
                }
            } label: {
                Label("问 AI", systemImage: "sparkles")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showAIExplanation) {
                if let advice = viewModel.aiAdviceByAppID[app.id] {
                    AIExplainPopover(
                        title: app.name,
                        advice: advice,
                        isAIConfigured: viewModel.aiSettings.isAIConfigured,
                        isRefreshing: viewModel.isAnalyzingAI,
                        onRefresh: { Task { await viewModel.askAI(for: app, forceRefresh: true) } },
                        onOpenAISettings: {
                            showAIExplanation = false
                            viewModel.aiSettings.openSettingsPage()
                        }
                    )
                } else {
                    ProgressView("正在向 AI 询问该软件用途...")
                        .padding(20)
                }
            }
        }
        .padding(16)
    }

    private var contentList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $viewModel.includeAppBundle) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("应用程序本体（.app）")
                                .font(.subheadline.weight(.medium))
                            Text(app.bundlePath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: app.bundleSizeBytes, countStyle: .file))
                            .font(.caption.monospacedDigit())
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))

                if app.installSource == .homebrew, let token = app.homebrewCaskToken {
                    Toggle("同步执行 Homebrew 卸载（brew uninstall --cask \(token)）", isOn: $viewModel.syncHomebrewUninstall)
                        .font(.caption)
                }

                HStack {
                    Text("关联残留文件（\(viewModel.relatedItems.count) 项）")
                        .font(.headline)
                    Spacer()
                    if viewModel.isScanningRelated {
                        ProgressView().controlSize(.small)
                    }
                }

                if viewModel.relatedItems.isEmpty && !viewModel.isScanningRelated {
                    Text("未在资源库中发现明显的关联残留文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(viewModel.relatedItems) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { viewModel.selectedRelatedIDs.contains(item.id) },
                                set: { checked in
                                    if checked {
                                        viewModel.selectedRelatedIDs.insert(item.id)
                                    } else {
                                        viewModel.selectedRelatedIDs.remove(item.id)
                                    }
                                }
                            ))
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.displayName)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    if item.requiresPrivilege {
                                        Text("需提权")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.orange.opacity(0.15), in: Capsule())
                                            .foregroundStyle(.orange)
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
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)

                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.plain)
                            .help("在 Finder 中显示")
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(16)
        }
    }

    private var footerActionBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("预计释放空间")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(ByteCountFormatter.string(fromByteCount: viewModel.totalSelectedRemovalBytes, countStyle: .file))
                    .font(.headline.monospacedDigit())
            }
            Spacer()
            Button(role: .destructive) {
                showConfirmAlert = true
            } label: {
                if viewModel.isUninstalling {
                    ProgressView().controlSize(.small)
                } else {
                    Label("彻底卸载选中项", systemImage: "trash")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(viewModel.isUninstalling || (!viewModel.includeAppBundle && viewModel.selectedRelatedIDs.isEmpty))
        }
        .padding(16)
    }
}
