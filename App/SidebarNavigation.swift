import Foundation

public enum SidebarDestination: String, CaseIterable, Identifiable, Hashable {
    case smartClean
    case appUninstaller
    case orphanCleaner
    case cacheCleaner
    case archiveCleaner
    case binarySlimmer
    case memoryOptimizer
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .smartClean: return "一键清理"
        case .appUninstaller: return "应用清理"
        case .orphanCleaner: return "历史残留"
        case .cacheCleaner: return "应用缓存"
        case .archiveCleaner: return "安装包与压缩包"
        case .binarySlimmer: return "软件瘦身"
        case .memoryOptimizer: return "内存优化"
        case .settings: return "AI 与设置"
        }
    }

    public var systemImage: String {
        switch self {
        case .smartClean: return "sparkles"
        case .appUninstaller: return "square.grid.2x2"
        case .orphanCleaner: return "trash.slash"
        case .cacheCleaner: return "internaldrive"
        case .archiveCleaner: return "doc.zipper"
        case .binarySlimmer: return "scissors"
        case .memoryOptimizer: return "memorychip"
        case .settings: return "gearshape"
        }
    }

    public var subtitle: String {
        switch self {
        case .smartClean: return "综合扫描安全项，一键释放空间"
        case .appUninstaller: return "管理 Homebrew / App Store / 手动应用"
        case .orphanCleaner: return "清理历史卸载残留与更新包"
        case .cacheCleaner: return "不卸载清理微信、飞书、音乐与 AI 软件缓存"
        case .archiveCleaner: return "整理过期 .dmg / .pkg / .zip"
        case .binarySlimmer: return "安全裁剪未使用的 CPU 架构切片"
        case .memoryOptimizer: return "实时监控内存压力并释放非活跃内存"
        case .settings: return "配置大模型 API Key（支持中转站）与偏好"
        }
    }
}
