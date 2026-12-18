import SwiftUI

/// 统一的“重新扫描”按钮：扫描期间自动变灰禁用，且左侧刷新图标持续旋转。
struct SpinningRefreshButton: View {
    let title: String
    let isScanning: Bool
    let action: () -> Void

    @State private var rotationDegrees: Double = 0

    init(title: String = "重新扫描", isScanning: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isScanning = isScanning
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(rotationDegrees))
                Text(isScanning ? "扫描中..." : title)
            }
        }
        .buttonStyle(.bordered)
        .disabled(isScanning)
        .onAppear {
            updateAnimation(scanning: isScanning)
        }
        .onChange(of: isScanning) { _, newValue in
            updateAnimation(scanning: newValue)
        }
    }

    private func updateAnimation(scanning: Bool) {
        if scanning {
            rotationDegrees = 0
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                rotationDegrees = 360
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                rotationDegrees = 0
            }
        }
    }
}

/// 统一的“AI 批量评估”按钮：未配置 API Key 时明确弹窗提示并可直达配置页，杜绝无反应或冒充 AI 评分。
struct AIBatchActionButton: View {
    let title: String
    let isAnalyzing: Bool
    let isDisabled: Bool
    let aiSettings: AISettingsViewModel
    let onRunAI: () -> Void
    let onRunLocalRuleFallback: () -> Void

    @State private var showUnconfiguredAlert: Bool = false

    init(
        title: String = "AI 批量评估",
        isAnalyzing: Bool,
        isDisabled: Bool,
        aiSettings: AISettingsViewModel,
        onRunAI: @escaping () -> Void,
        onRunLocalRuleFallback: @escaping () -> Void
    ) {
        self.title = title
        self.isAnalyzing = isAnalyzing
        self.isDisabled = isDisabled
        self.aiSettings = aiSettings
        self.onRunAI = onRunAI
        self.onRunLocalRuleFallback = onRunLocalRuleFallback
    }

    var body: some View {
        Button {
            if aiSettings.isAIConfigured {
                onRunAI()
            } else {
                showUnconfiguredAlert = true
            }
        } label: {
            if isAnalyzing {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("AI 分析中...")
                }
            } else {
                Label(title, systemImage: "sparkles")
            }
        }
        .buttonStyle(.bordered)
        .disabled(isAnalyzing || isDisabled)
        .alert("尚未配置大模型 API Key", isPresented: $showUnconfiguredAlert) {
            Button("前往 AI 配置") {
                aiSettings.openSettingsPage()
            }
            Button("使用本地规则评分") {
                onRunLocalRuleFallback()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(aiSettings.unconfiguredReason)。配置自己的 API Key（支持 OpenAI 官方、DeepSeek、各类中转站与本地 Ollama）后即可启用真实 AI 评估；你也可以先查看基于本地规则的基础评分。")
        }
    }
}
