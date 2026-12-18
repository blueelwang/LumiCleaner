import AIAdvisor
import SwiftUI

struct AIExplainPopover: View {
    let title: String
    let advice: AIItemAdvice
    let isAIConfigured: Bool
    let isRefreshing: Bool
    let onRefresh: () -> Void
    let onOpenAISettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                AIScoreBadge(advice: advice)
            }

            if !isAIConfigured {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(.orange)
                    Text("尚未配置大模型 API Key，当前为本地基础规则评估")
                        .font(.caption)
                    Spacer()
                    Button("去配置", action: onOpenAISettings)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("这是什么？")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(advice.description)
                    .font(.callout)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("推荐理由")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(advice.reason)
                    .font(.callout)
            }

            if let risk = advice.riskWarning, !risk.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(risk)
                        .font(.caption)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Text(advice.source == .aiModel ? "来源：AI 模型分析（已脱敏）" : "来源：本地规则评估")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if isAIConfigured {
                    Button {
                        onRefresh()
                    } label: {
                        if isRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("刷新 AI 评估", systemImage: "sparkles")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isRefreshing)
                }
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}
