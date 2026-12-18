import SmartClean
import SwiftUI

struct CleanReportCardView: View {
    let report: SmartCleanReport
    let cumulativeFreedBytes: Int64
    let onScanAgain: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.green)

                    Text("清理完成")
                        .font(.title.bold())

                    Text("本次共释放 \(ByteCountFormatter.string(fromByteCount: report.totalFreedBytes, countStyle: .file))")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.green)

                    Text("已处理 \(report.succeededCount) 项 · 累计已为你的 Mac 释放 \(ByteCountFormatter.string(fromByteCount: cumulativeFreedBytes, countStyle: .file))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)

                if !report.breakdowns.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("本次各分类释放贡献")
                            .font(.headline)

                        ForEach(report.breakdowns) { item in
                            let ratio = report.totalFreedBytes > 0
                                ? Double(item.freedBytes) / Double(report.totalFreedBytes)
                                : 0
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.bucket.title)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(item.itemCount) 项 · \(ByteCountFormatter.string(fromByteCount: item.freedBytes, countStyle: .file))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                ProgressView(value: min(1.0, max(0.0, ratio)))
                                    .tint(.green)
                            }
                        }
                    }
                    .padding(18)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }

                if !report.failures.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("以下 \(report.failures.count) 项未能清理（权限不足或文件占用）", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)

                        ForEach(report.failures.prefix(8)) { failure in
                            HStack {
                                Text(failure.item.displayName)
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Text(failure.reason)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }

                Button("再次综合扫描", action: onScanAgain)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            .padding(28)
            .frame(maxWidth: 680)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
