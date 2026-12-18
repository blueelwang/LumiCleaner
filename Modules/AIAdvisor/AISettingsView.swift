import AIAdvisor
import SwiftUI

struct AISettingsView: View {
    @Bindable var viewModel: AISettingsViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                presetSection
                connectionFormSection
                privacyCard
            }
            .padding(24)
        }
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("AI 智能助手配置（BYOK）")
                    .font(.title2.bold())
                Text("接入你自己的大模型 API Key（支持 OpenAI 官方、DeepSeek、各类中转站及本地 Ollama）")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("启用 AI 分析", isOn: $viewModel.config.isEnabled)
                .toggleStyle(.switch)
                .onChange(of: viewModel.config.isEnabled) { _, _ in
                    viewModel.saveSettings()
                }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("快捷模板")
                .font(.headline)
            HStack(spacing: 10) {
                ForEach(AIProviderPreset.builtInPresets) { preset in
                    Button(preset.name) {
                        viewModel.applyPreset(preset)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var connectionFormSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("接口与模型参数")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Base URL")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .trailing)
                    TextField("https://your-relay.com/v1", text: $viewModel.config.baseURL)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("API Key")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .trailing)
                    SecureField("sk-...（本地 Ollama 可留空）", text: $viewModel.apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("模型名称")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .trailing)
                    HStack {
                        TextField("例如 gpt-4o-mini / deepseek-chat", text: $viewModel.config.modelName)
                            .textFieldStyle(.roundedBorder)

                        if !viewModel.availableModels.isEmpty {
                            Picker("", selection: $viewModel.config.modelName) {
                                ForEach(viewModel.availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                            .frame(width: 180)
                        }

                        Button {
                            Task { await viewModel.fetchModelList() }
                        } label: {
                            if viewModel.isFetchingModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("拉取模型")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isFetchingModels)
                    }
                }
            }

            if let message = viewModel.statusMessage {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(viewModel.statusIsError ? .orange : .green)
                    Text(message)
                        .font(.caption)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((viewModel.statusIsError ? Color.orange : Color.green).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 12) {
                Button("保存配置") {
                    viewModel.saveSettings()
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task { await viewModel.testConnection() }
                } label: {
                    if viewModel.isTestingConnection {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("测试连接", systemImage: "network")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isTestingConnection)
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("隐私与 Token 节省策略", systemImage: "hand.raised.fill")
                .font(.headline)
                .foregroundStyle(.blue)
            Text("1. API Key 仅加密保存在你的 macOS Keychain 中，绝不写入明文文件。")
            Text("2. 发送给大模型的仅限脱敏元数据（路径中的系统用户名会强制替换为 ~），绝不读取或上传任何文件内容或聊天记录。")
            Text("3. 采用按需触发（一键批量分析 + 单项“问 AI”）并缓存结果 30 天；未配置或离线时自动回退本地规则推荐值。")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}
