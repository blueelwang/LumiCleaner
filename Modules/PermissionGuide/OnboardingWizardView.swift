import AppKit
import SwiftUI

struct OnboardingWizardView: View {
    let permissionService: PermissionStatusService
    let onFinish: () -> Void
    let onOpenAISettings: () -> Void

    @State private var currentStep: Int = 0
    @State private var didCopyAppPath: Bool = false

    var body: some View {
        VStack(spacing: 24) {
            headerSection

            stepIndicator

            Group {
                switch currentStep {
                case 0:
                    fullDiskAccessStep
                case 1:
                    privilegedHelperStep
                default:
                    aiOptionalStep
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(20)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))

            footerActions
        }
        .padding(28)
        .frame(width: 580)
        .onAppear {
            permissionService.refreshAll()
            permissionService.startPolling()
        }
        .onDisappear {
            permissionService.stopPolling()
        }
    }

    private var headerSection: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 38))
                .foregroundStyle(.tint)
            Text("欢迎使用 LumiCleaner")
                .font(.title2.bold())
            Text("只需 1 分钟完成基础授权，即可安全、彻底地清理 Mac。所有扫描均在本地完成，绝不上传文件内容。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 12) {
            stepPill(index: 0, title: "1. 磁盘权限", done: permissionService.hasFullDiskAccess)
            stepPill(index: 1, title: "2. 特权助手", done: permissionService.helperStatus == .enabled)
            stepPill(index: 2, title: "3. AI 助手（可选）", done: false)
        }
    }

    private func stepPill(index: Int, title: String, done: Bool) -> some View {
        Button {
            currentStep = index
        } label: {
            HStack(spacing: 6) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                Text(title)
                    .font(.caption.weight(currentStep == index ? .semibold : .regular))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                currentStep == index ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    private var fullDiskAccessStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("完整磁盘访问权限（推荐）", systemImage: "externaldrive.badge.checkmark")
                    .font(.headline)
                Spacer()
                statusBadge(
                    title: permissionService.hasFullDiskAccess ? "已授权" : "未授权",
                    color: permissionService.hasFullDiskAccess ? .green : .orange
                )
            }

            Text("用于扫描微信/飞书沙盒缓存、历史卸载残留与下载目录安装包。如果不授权，macOS 会拦截对 ~/Library/Containers 的扫描。")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("操作步骤：")
                    .font(.caption.weight(.semibold))
                Text("1. 点击「打开系统设置」直达完全磁盘访问权限列表")
                Text("2. macOS 通常不会自动将未授权应用加入该列表：直接拖动下方图标到系统设置列表即可添加（或点左下角 + 号后按 ⌘⇧G 粘贴路径）")
                Text("3. 打开开关后返回本窗口，系统将在 2 秒内自动识别生效")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !permissionService.hasFullDiskAccess {
                draggableAppCard
            }

            HStack(spacing: 8) {
                Button("打开系统设置") {
                    permissionService.openFullDiskAccessSettings()
                }
                .buttonStyle(.borderedProminent)

                Button("在 Finder 中显示") {
                    permissionService.revealCurrentAppInFinder()
                }
                .buttonStyle(.bordered)

                Button(didCopyAppPath ? "已复制路径" : "复制路径") {
                    permissionService.copyCurrentAppPathToPasteboard()
                    didCopyAppPath = true
                    Task {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        didCopyAppPath = false
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("刷新状态") {
                    permissionService.refreshAll()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var draggableAppCard: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("LumiCleaner.app")
                        .font(.subheadline.weight(.semibold))
                    Label("按住拖入系统设置列表", systemImage: "hand.draw")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.tint)
                }
                Text(permissionService.currentAppBundlePath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(.secondary.opacity(0.45))
        )
        .onDrag {
            NSItemProvider(object: permissionService.currentAppBundleURL as NSURL)
        }
        .help("直接按住此处并拖入「系统设置 → 完全磁盘访问权限」列表")
    }

    private var privilegedHelperStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("特权助手（解决“删不掉”与内存释放）", systemImage: "lock.shield")
                    .font(.headline)
                Spacer()
                statusBadge(
                    title: permissionService.helperStatus.rawValue,
                    color: permissionService.helperStatus == .enabled ? .green : .blue
                )
            }

            Text("用于清理 /Library 系统级残留、停止后台守护进程与释放非活跃内存（purge）。采用苹果官方 SMAppService 机制，授权一次即可长期免打扰。")
                .font(.callout)
                .foregroundStyle(.secondary)

            if let error = permissionService.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack {
                Button("授权安装特权助手") {
                    permissionService.registerPrivilegedHelper()
                }
                .buttonStyle(.borderedProminent)

                if permissionService.helperStatus == .requiresApproval {
                    Button("打开登录项设置") {
                        permissionService.openLoginItemsSettings()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var aiOptionalStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("AI 智能助手（完全可选）", systemImage: "brain")
                .font(.headline)

            Text("你可以配置自己的大模型 API Key（支持 OpenAI、DeepSeek、各类中转站及本地 Ollama），让 LumiCleaner 解释未知软件与残留目录的用途，并给出清理推荐分。")
                .font(.callout)
                .foregroundStyle(.secondary)

            Text("• API Key 加密保存于系统 Keychain，不配置也能 100% 使用全部基础清理功能。\n• 仅发送脱敏元数据，绝不读取或上传任何文件内容。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("现在去配置 AI 模型") {
                onOpenAISettings()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var footerActions: some View {
        HStack {
            Button("稍后配置") {
                onFinish()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            if currentStep > 0 {
                Button("上一步") {
                    currentStep -= 1
                }
                .buttonStyle(.bordered)
            }

            if currentStep < 2 {
                Button("下一步") {
                    currentStep += 1
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("开始使用") {
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func statusBadge(title: String, color: Color) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
