import AIAdvisor
import SwiftUI

struct AIScoreBadge: View {
    let advice: AIItemAdvice

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: advice.source == .aiModel ? "sparkles" : "list.bullet.rectangle.portrait")
                .font(.caption2)
            Text(labelText)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(badgeColor.opacity(0.15), in: Capsule())
        .foregroundStyle(badgeColor)
    }

    private var labelText: String {
        if advice.source == .aiModel {
            return "AI \(advice.score)分 · \(advice.level.title)"
        }
        return "规则 \(advice.score)分 · \(advice.level.title)"
    }

    private var badgeColor: Color {
        if advice.source == .localRule {
            return .secondary
        }
        switch advice.level {
        case .stronglyRecommended: return .green
        case .recommended: return .blue
        case .caution: return .orange
        case .keep: return .red
        }
    }
}
