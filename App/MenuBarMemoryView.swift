import MemoryOptimizer
import SwiftUI

struct MenuBarMemoryView: View {
    let viewModel: MemoryDashboardViewModel
    let onOpenMainWindow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("LumiCleaner 内存监控", systemImage: "memorychip")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let snapshot = viewModel.snapshot {
                    Text(snapshot.pressure.displayTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(viewModel.pressureColor)
                }
            }

            if let snapshot = viewModel.snapshot {
                ProgressView(value: snapshot.usageRatio)
                    .tint(viewModel.pressureColor)

                HStack {
                    Text("已用 \(ByteCountFormatter.string(fromByteCount: Int64(snapshot.usedBytes), countStyle: .memory))")
                    Spacer()
                    Text("可用 \(ByteCountFormatter.string(fromByteCount: Int64(snapshot.availableBytes), countStyle: .memory))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let message = viewModel.statusBannerMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(viewModel.statusBannerIsError ? .orange : .green)
            }

            Divider()

            HStack {
                Button("释放非活跃内存") {
                    Task { await viewModel.optimizeMemory() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.isOptimizing)

                Spacer()

                Button("打开主窗口", action: onOpenMainWindow)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}
