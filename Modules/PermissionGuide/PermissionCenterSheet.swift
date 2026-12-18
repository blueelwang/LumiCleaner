import AppKit
import SwiftUI

struct PermissionCenterSheet: View {
    let permissionService: PermissionStatusService
    @Environment(\.dismiss) private var dismiss
    @State private var didCopyAppPath: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("权限状态中心")
                        .font(.title3.bold())
                    Text("随时检查或补全 LumiCleaner 所需的系统授权")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

            Divider()

            permissionRow(
                icon: "externaldrive.badge.checkmark",
                title: "完整磁盘访问权限（Full Disk Access）",
                description: "允许扫描应用沙盒容器、微信/飞书缓存与历史卸载残留",
                statusText: permissionService.hasFullDiskAccess ? "已授权" : "未授权",
                statusColor: permissionService.hasFullDiskAccess ? .green : .orange,
                actionTitle: "前往系统设置",
                action: { permissionService.openFullDiskAccessSettings() }
            )

            permissionRow(
                icon: "square.grid.2x2",
                title: "App 管理权限（App Management）",
                description: "允许修改 /Applications 下的其他应用（用于软件瘦身与应用彻底卸载，开启后可免密操作）",
                statusText: "建议开启",
                statusColor: .blue,
                actionTitle: "前往 App 管理",
                action: { permissionService.openAppManagementSettings() }
            )

            permissionRow(
                icon: "lock.shield",
                title: "特权助手（SMAppService Helper）",
                description: "用于提权删除 /Library 系统残留、卸载后台服务与执行内存释放",
                statusText: permissionService.helperStatus.rawValue,
                statusColor: permissionService.helperStatus == .enabled ? .green : .blue,
                actionTitle: permissionService.helperStatus == .requiresApproval ? "打开登录项设置" : "安装/授权",
                action: {
                    if permissionService.helperStatus == .requiresApproval {
                        permissionService.openLoginItemsSettings()
                    } else {
                        permissionService.registerPrivilegedHelper()
                    }
                }
            )

            if let error = permissionService.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if !permissionService.hasFullDiskAccess {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("列表未出现 LumiCleaner？")
                                .font(.caption.weight(.semibold))
                            Label("直接拖我到系统设置列表", systemImage: "hand.draw")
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
                .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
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

            HStack {
                Button("在 Finder 中显示") {
                    permissionService.revealCurrentAppInFinder()
                }
                .buttonStyle(.bordered)
                .help("若系统设置列表中未出现 LumiCleaner，可直接将它从 Finder 拖入权限列表")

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
                Button("刷新检测状态") {
                    permissionService.refreshAll()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            permissionService.refreshAll()
            permissionService.startPolling()
        }
        .onDisappear {
            permissionService.stopPolling()
        }
    }

    private func permissionRow(
        icon: String,
        title: String,
        description: String,
        statusText: String,
        statusColor: Color,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(statusColor)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(statusText)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(statusColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(statusColor)
                }
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(actionTitle, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }
}
