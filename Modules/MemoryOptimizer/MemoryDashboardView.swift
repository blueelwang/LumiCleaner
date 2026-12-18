import MemoryOptimizer
import SwiftUI

struct MemoryDashboardView: View {
    let viewModel: MemoryDashboardViewModel
    @Binding var showMenuBarMonitor: Bool
    let onOpenPermissions: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar

                if let banner = viewModel.statusBannerMessage {
                    statusBanner(message: banner, isError: viewModel.statusBannerIsError)
                }

                if let snapshot = viewModel.snapshot {
                    overviewCard(snapshot: snapshot)
                    breakdownGrid(snapshot: snapshot)
                } else {
                    ProgressView("正在读取系统内存指标...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }

                topProcessesCard
            }
            .padding(24)
        }
        .onAppear {
            viewModel.refreshNow()
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("内存监控与优化")
                    .font(.title2.bold())
                Text("实时查看物理内存构成与系统压力，按需释放非活跃缓存页")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Toggle("菜单栏常驻", isOn: $showMenuBarMonitor)
                .toggleStyle(.switch)
                .controlSize(.small)
                .padding(.trailing, 8)

            Button {
                Task { await viewModel.optimizeMemory() }
            } label: {
                if viewModel.isOptimizing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label("释放非活跃内存", systemImage: "bolt.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isOptimizing)
        }
    }

    private func statusBanner(message: String, isError: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(message)
                .font(.callout)
            Spacer()
            if isError {
                Button("检查助手权限", action: onOpenPermissions)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background((isError ? Color.orange : Color.green).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func overviewCard(snapshot: MemorySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("已使用 \(formatBytes(snapshot.usedBytes)) / \(formatBytes(snapshot.totalBytes))")
                        .font(.headline)
                    Text("当前可用内存：\(formatBytes(snapshot.availableBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.pressureColor)
                        .frame(width: 9, height: 9)
                    Text("内存压力：\(snapshot.pressure.displayTitle)")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(viewModel.pressureColor.opacity(0.14), in: Capsule())
            }

            ProgressView(value: snapshot.usageRatio)
                .tint(viewModel.pressureColor)

            Text("提示：macOS 会自动利用空闲内存缓存常用文件以加快打开速度，仅建议在系统明显卡顿或内存压力偏高时执行清理。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    private func breakdownGrid(snapshot: MemorySnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            metricTile(title: "活跃内存 (Active)", value: formatBytes(snapshot.activeBytes), accent: .blue)
            metricTile(title: "核心联动 (Wired)", value: formatBytes(snapshot.wiredBytes), accent: .purple)
            metricTile(title: "压缩内存 (Compressed)", value: formatBytes(snapshot.compressedBytes), accent: .orange)
            metricTile(title: "非活跃/缓存", value: formatBytes(snapshot.inactiveBytes), accent: .teal)
            metricTile(title: "交换区 (Swap)", value: formatBytes(snapshot.swapUsedBytes), accent: .gray)
        }
    }

    private func metricTile(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
    }

    private var topProcessesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("高内存占用应用（Top 10）")
                    .font(.headline)
                Spacer()
                Button("刷新") {
                    viewModel.refreshNow()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if viewModel.topProcesses.isEmpty {
                Text("暂无可展示的运行应用数据")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.topProcesses) { proc in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(proc.name)
                                    .font(.subheadline.weight(.medium))
                                if let bundleID = proc.bundleIdentifier {
                                    Text(bundleID)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(formatBytes(proc.residentBytes))
                                .font(.subheadline.monospacedDigit())
                                .padding(.trailing, 8)
                            if proc.isTerminatable {
                                Button("退出") {
                                    viewModel.terminateApp(pid: proc.pid)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Text("系统/当前")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 56)
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        if proc.id != viewModel.topProcesses.last?.id {
                            Divider()
                        }
                    }
                }
                .background(.quaternary.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }
}
