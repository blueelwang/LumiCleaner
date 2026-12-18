import Foundation
import LumiCoreFoundation

public enum CacheAppDomain: String, Codable, Sendable, CaseIterable {
    case communication = "通讯与办公"
    case music = "音乐软件"
    case aiAgent = "AI Agent 与编程"
    case browser = "主流浏览器"
    case developer = "开发工具"
    case general = "其他应用缓存"
}

public struct CacheRuleTarget: Codable, Sendable, Hashable {
    public let id: String
    public let title: String
    /// Relative to user home directory, supports `*` single-segment wildcards.
    public let relativePattern: String
    public let safetyLevel: SafetyLevel
    public let supportsAgeFilter: Bool
    public let impactNote: String

    public init(
        id: String,
        title: String,
        relativePattern: String,
        safetyLevel: SafetyLevel,
        supportsAgeFilter: Bool = false,
        impactNote: String
    ) {
        self.id = id
        self.title = title
        self.relativePattern = relativePattern
        self.safetyLevel = safetyLevel
        self.supportsAgeFilter = supportsAgeFilter
        self.impactNote = impactNote
    }
}

public struct AppCacheRule: Codable, Sendable, Identifiable {
    public let id: String
    public let appName: String
    public let bundleIDs: [String]
    public let domain: CacheAppDomain
    public let targets: [CacheRuleTarget]
    /// Hard-protected path substrings that must NEVER be returned or deleted.
    public let protectedSubstrings: [String]

    public init(
        id: String,
        appName: String,
        bundleIDs: [String],
        domain: CacheAppDomain,
        targets: [CacheRuleTarget],
        protectedSubstrings: [String]
    ) {
        self.id = id
        self.appName = appName
        self.bundleIDs = bundleIDs
        self.domain = domain
        self.targets = targets
        self.protectedSubstrings = protectedSubstrings
    }
}

public struct AppCacheGroup: Identifiable, Sendable {
    public let id: String
    public let appName: String
    public let bundleIDs: [String]
    public let domain: CacheAppDomain
    public let items: [CleanItem]

    public var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    public init(
        id: String,
        appName: String,
        bundleIDs: [String],
        domain: CacheAppDomain,
        items: [CleanItem]
    ) {
        self.id = id
        self.appName = appName
        self.bundleIDs = bundleIDs
        self.domain = domain
        self.items = items
    }
}

public enum BuiltInCacheRules {
    /// 全局绝对保护红线（任何规则都不可越过）。
    public static let globalProtectedSubstrings: [String] = [
        "/Message/msg_",
        "/Message/fts_",
        ".db",
        ".sqlite",
        "Keychain",
        "Cookies",
        "Login Data",
        "Bookmarks",
        "mcp_config.json",
        "/skills/",
        "/.claude/settings",
        "/.gemini/antigravity-cli/brain"
    ]

    public static let all: [AppCacheRule] = [
        // MARK: - 通讯与办公
        AppCacheRule(
            id: "wechat",
            appName: "微信 (WeChat)",
            bundleIDs: ["com.tencent.xinWeChat"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "wechat-l1-caches",
                    title: "微信临时缓存与日志（L1 安全）",
                    relativePattern: "Library/Containers/com.tencent.xinWeChat/Data/Library/Caches",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理微信运行日志、网页与临时缓存，绝不影响聊天记录与登录状态"
                ),
                CacheRuleTarget(
                    id: "wechat-v3-l2-media",
                    title: "微信 3.x 聊天图片/视频/文件缓存（L2）",
                    relativePattern: "Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/*/*/Message/MessageTemp",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "清理聊天接收的临时图片、视频和文件缓存，不触碰聊天文字记录数据库"
                ),
                CacheRuleTarget(
                    id: "wechat-v4-l1-cache",
                    title: "微信 4.x 临时缓存（L1 安全）",
                    relativePattern: "Library/Containers/com.tencent.xinWeChat/Data/Documents/xwechat_files/*/cache",
                    safetyLevel: .safeL1,
                    impactNote: "微信 4.x 临时缓存目录，可安全重建"
                ),
                CacheRuleTarget(
                    id: "wechat-v4-l2-msg-attach",
                    title: "微信 4.x 聊天附件与媒体缓存（L2）",
                    relativePattern: "Library/Containers/com.tencent.xinWeChat/Data/Documents/xwechat_files/*/msg/attach",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "微信 4.x 聊天接收的图片/视频/附件，建议配合按天数保留过滤"
                )
            ],
            protectedSubstrings: ["/Message/msg", "/db_storage/", "/Contact/", "/Favorites/", "KeyValue"]
        ),
        AppCacheRule(
            id: "feishu",
            appName: "飞书 (Feishu / Lark)",
            bundleIDs: ["com.electron.lark", "com.bytedance.lark"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "feishu-l1-webcache",
                    title: "飞书网页与渲染缓存（L1 安全）",
                    relativePattern: "Library/Application Support/LarkShell/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "Chromium/Electron 网页缓存，清理后不掉登录态"
                ),
                CacheRuleTarget(
                    id: "feishu-l1-codecache",
                    title: "飞书代码与 GPU 缓存（L1 安全）",
                    relativePattern: "Library/Application Support/LarkShell/Code Cache",
                    safetyLevel: .safeL1,
                    impactNote: "脚本编译缓存，重启飞书自动重建"
                ),
                CacheRuleTarget(
                    id: "feishu-l1-logs",
                    title: "飞书运行日志（L1 安全）",
                    relativePattern: "Library/Application Support/LarkShell/logs",
                    safetyLevel: .safeL1,
                    impactNote: "历史调试日志，可安全清理"
                ),
                CacheRuleTarget(
                    id: "feishu-l2-sdk-files",
                    title: "飞书离线图片与文件缓存（L2）",
                    relativePattern: "Library/Application Support/LarkShell/sdk_storage/*/resources",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "消息与云文档保存在云端，清理本地媒体缓存后重新打开会自动拉取"
                )
            ],
            protectedSubstrings: ["Local Storage", "Session Storage", "Cookies", "Preferences"]
        ),
        AppCacheRule(
            id: "wecom",
            appName: "企业微信",
            bundleIDs: ["com.tencent.WeWorkMac"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "wecom-l1-caches",
                    title: "企业微信临时缓存（L1 安全）",
                    relativePattern: "Library/Containers/com.tencent.WeWorkMac/Data/Library/Caches",
                    safetyLevel: .safeL1,
                    impactNote: "临时缓存与日志，不影响聊天记录"
                )
            ],
            protectedSubstrings: ["/Data/Documents/Profiles/", ".db"]
        ),
        AppCacheRule(
            id: "dingtalk",
            appName: "钉钉 (DingTalk)",
            bundleIDs: ["com.alibaba.DingTalkMac"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "dingtalk-l1-caches",
                    title: "钉钉临时缓存（L1 安全）",
                    relativePattern: "Library/Caches/com.alibaba.DingTalkMac",
                    safetyLevel: .safeL1,
                    impactNote: "临时网页与日志缓存，可安全重建"
                )
            ],
            protectedSubstrings: [".db", "Cookies"]
        ),
        AppCacheRule(
            id: "qq",
            appName: "QQ",
            bundleIDs: ["com.tencent.qq"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "qq-l1-caches",
                    title: "QQ 临时缓存（L1 安全）",
                    relativePattern: "Library/Containers/com.tencent.qq/Data/Library/Caches",
                    safetyLevel: .safeL1,
                    impactNote: "QQ 运行临时缓存，不影响聊天数据库"
                )
            ],
            protectedSubstrings: ["nt_db", ".db"]
        ),
        AppCacheRule(
            id: "slack",
            appName: "Slack",
            bundleIDs: ["com.tinyspeck.slackmacgap"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "slack-l1-cache",
                    title: "Slack 网页与代码缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Slack/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "Electron 缓存，清理后不退出工作区登录"
                ),
                CacheRuleTarget(
                    id: "slack-l1-serviceworker",
                    title: "Slack Service Worker 缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Slack/Service Worker/CacheStorage",
                    safetyLevel: .safeL1,
                    impactNote: "可安全重建的前端资源缓存"
                )
            ],
            protectedSubstrings: ["Local Storage", "Cookies", "storage/root-state.json"]
        ),
        AppCacheRule(
            id: "telegram",
            appName: "Telegram",
            bundleIDs: ["ru.keepcoder.Telegram", "org.telegram.desktop"],
            domain: .communication,
            targets: [
                CacheRuleTarget(
                    id: "telegram-l2-media",
                    title: "Telegram 媒体缓存（L2）",
                    relativePattern: "Library/Group Containers/*.ru.keepcoder.Telegram/stable/account-*/postbox/media",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "聊天记录与媒体保存在 Telegram 云端，清理本地缓存后可随时重新加载"
                )
            ],
            protectedSubstrings: ["postbox/db", "keychain"]
        ),

        // MARK: - 音乐软件
        AppCacheRule(
            id: "netease-music",
            appName: "网易云音乐",
            bundleIDs: ["com.netease.163music"],
            domain: .music,
            targets: [
                CacheRuleTarget(
                    id: "netease-l1-web",
                    title: "网易云音乐网页与封面缓存（L1 安全）",
                    relativePattern: "Library/Containers/com.netease.163music/Data/Caches",
                    safetyLevel: .safeL1,
                    impactNote: "封面图、歌词与网页缓存，可安全重建"
                ),
                CacheRuleTarget(
                    id: "netease-l2-audio",
                    title: "网易云音乐在线试听音频缓存（L2）",
                    relativePattern: "Library/Containers/com.netease.163music/Data/Library/Application Support/NeteaseMusic/Cache",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "仅清理在线试听缓存，不删除用户手动下载到本地曲库的音乐文件"
                )
            ],
            protectedSubstrings: ["Download", "Music", "local_music", ".db"]
        ),
        AppCacheRule(
            id: "qq-music",
            appName: "QQ 音乐",
            bundleIDs: ["com.tencent.QQMusicMac"],
            domain: .music,
            targets: [
                CacheRuleTarget(
                    id: "qqmusic-l1-cache",
                    title: "QQ 音乐临时缓存（L1 安全）",
                    relativePattern: "Library/Containers/com.tencent.QQMusicMac/Data/Library/Caches",
                    safetyLevel: .safeL1,
                    impactNote: "封面与日志缓存，不影响歌单与本地下载歌曲"
                ),
                CacheRuleTarget(
                    id: "qqmusic-l2-audio",
                    title: "QQ 音乐试听缓存（L2）",
                    relativePattern: "Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac/iMusic",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "在线播放缓存的音频块，重新播放时会自动加载"
                )
            ],
            protectedSubstrings: ["Download", "LocalMusic", ".db"]
        ),
        AppCacheRule(
            id: "spotify",
            appName: "Spotify",
            bundleIDs: ["com.spotify.client"],
            domain: .music,
            targets: [
                CacheRuleTarget(
                    id: "spotify-l2-storage",
                    title: "Spotify 在线音频缓存（L2）",
                    relativePattern: "Library/Application Support/Spotify/PersistentCache/Storage",
                    safetyLevel: .reviewL2,
                    supportsAgeFilter: true,
                    impactNote: "流媒体播放缓存，清理后不退出账号，重播会自动重新缓冲"
                ),
                CacheRuleTarget(
                    id: "spotify-l1-cache",
                    title: "Spotify 临时缓存（L1 安全）",
                    relativePattern: "Library/Caches/com.spotify.client",
                    safetyLevel: .safeL1,
                    impactNote: "封面与临时缓存，可安全重建"
                )
            ],
            protectedSubstrings: ["prefs", "Users"]
        ),
        AppCacheRule(
            id: "apple-music-cache",
            appName: "Apple Music 媒体缓存",
            bundleIDs: ["com.apple.Music"],
            domain: .music,
            targets: [
                CacheRuleTarget(
                    id: "applemusic-l1-cache",
                    title: "Music 封面与流媒体缓存（L1 安全）",
                    relativePattern: "Library/Caches/com.apple.Music",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理流媒体临时缓存，绝不触碰 ~/Music 本地曲库"
                )
            ],
            protectedSubstrings: ["/Music/Music/Media", "Music Library.musiclibrary"]
        ),
        AppCacheRule(
            id: "soda-music",
            appName: "汽水音乐",
            bundleIDs: ["com.luna.music", "com.bytedance.soda"],
            domain: .music,
            targets: [
                CacheRuleTarget(
                    id: "soda-l1-cache",
                    title: "汽水音乐临时缓存（L1 安全）",
                    relativePattern: "Library/Application Support/SodaMusic/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "网页与封面临时缓存，不影响登录与歌单"
                )
            ],
            protectedSubstrings: ["Local Storage", "Cookies"]
        ),

        // MARK: - AI Agent 与 AI 编程软件
        AppCacheRule(
            id: "cursor",
            appName: "Cursor",
            bundleIDs: ["com.todesktop.230313mzl4w4u92"],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "cursor-l1-cache",
                    title: "Cursor 渲染与代码缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Cursor/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "Electron 渲染缓存，绝不触碰对话记录、Rules、MCP 与设置"
                ),
                CacheRuleTarget(
                    id: "cursor-l1-cacheddata",
                    title: "Cursor 历史版本编译缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Cursor/CachedData",
                    safetyLevel: .safeL1,
                    impactNote: "V8 字节码历史缓存，清理后可显著释放空间且不影响配置"
                ),
                CacheRuleTarget(
                    id: "cursor-l1-logs",
                    title: "Cursor 运行日志（L1 安全）",
                    relativePattern: "Library/Application Support/Cursor/logs",
                    safetyLevel: .safeL1,
                    impactNote: "历史调试日志，可安全清理"
                )
            ],
            protectedSubstrings: ["User/globalStorage", "User/workspaceStorage", "User/settings.json", "mcp.json", ".cursor"]
        ),
        AppCacheRule(
            id: "claude-desktop",
            appName: "Claude Desktop",
            bundleIDs: ["com.anthropic.claudefordesktop"],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "claude-l1-cache",
                    title: "Claude Desktop 网页与日志缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Claude/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理 Electron 临时缓存，绝不触碰 claude_desktop_config.json 与 MCP 配置"
                ),
                CacheRuleTarget(
                    id: "claude-l1-logs",
                    title: "Claude Desktop 运行日志（L1 安全）",
                    relativePattern: "Library/Logs/Claude",
                    safetyLevel: .safeL1,
                    impactNote: "运行与 MCP 调试日志，可安全清理"
                )
            ],
            protectedSubstrings: ["claude_desktop_config.json", "Local Storage", "Cookies"]
        ),
        AppCacheRule(
            id: "chatgpt-desktop",
            appName: "ChatGPT Desktop",
            bundleIDs: ["com.openai.chat"],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "chatgpt-l1-cache",
                    title: "ChatGPT 临时缓存（L1 安全）",
                    relativePattern: "Library/Caches/com.openai.chat",
                    safetyLevel: .safeL1,
                    impactNote: "临时网络与图片缓存，不影响云端对话与登录态"
                )
            ],
            protectedSubstrings: ["Cookies", "Keychain"]
        ),
        AppCacheRule(
            id: "cherry-studio",
            appName: "Cherry Studio",
            bundleIDs: ["com.kangfenmao.CherryStudio"],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "cherry-l1-cache",
                    title: "Cherry Studio 网页与 GPU 缓存（L1 安全）",
                    relativePattern: "Library/Application Support/CherryStudio/Cache",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理渲染缓存，绝不触碰本地知识库、对话数据与 API Key 配置"
                )
            ],
            protectedSubstrings: ["IndexedDB", "Local Storage", "Data", "config"]
        ),
        AppCacheRule(
            id: "windsurf",
            appName: "Windsurf",
            bundleIDs: ["com.exafunction.windsurf"],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "windsurf-l1-cache",
                    title: "Windsurf 渲染与历史编译缓存（L1 安全）",
                    relativePattern: "Library/Application Support/Windsurf/CachedData",
                    safetyLevel: .safeL1,
                    impactNote: "历史版本字节码缓存，不影响配置与插件"
                )
            ],
            protectedSubstrings: ["User/globalStorage", "User/settings.json", "mcp_config.json"]
        ),
        AppCacheRule(
            id: "ai-cli-agents",
            appName: "AI CLI Agents (Claude Code / Codex / Antigravity)",
            bundleIDs: [],
            domain: .aiAgent,
            targets: [
                CacheRuleTarget(
                    id: "claude-code-l1-debug",
                    title: "Claude Code 调试日志（L1 安全）",
                    relativePattern: ".claude/debug",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理 CLI 调试日志，绝不触碰配置、历史会话与 Skills"
                ),
                CacheRuleTarget(
                    id: "codex-l1-logs",
                    title: "Codex CLI 运行日志（L1 安全）",
                    relativePattern: ".codex/log",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理 CLI 日志文件，保护账号凭据与配置"
                )
            ],
            protectedSubstrings: ["settings.json", "auth.json", "config.toml", "mcp", "skills", "rules", "brain"]
        ),

        // MARK: - 主流浏览器
        AppCacheRule(
            id: "chrome",
            appName: "Google Chrome",
            bundleIDs: ["com.google.Chrome"],
            domain: .browser,
            targets: [
                CacheRuleTarget(
                    id: "chrome-l1-cache",
                    title: "Chrome 网页缓存（L1 安全）",
                    relativePattern: "Library/Caches/Google/Chrome",
                    safetyLevel: .safeL1,
                    impactNote: "仅清理网页资源缓存，绝不触碰书签、密码与登录态 Cookie"
                )
            ],
            protectedSubstrings: ["Bookmarks", "Login Data", "Cookies", "History"]
        ),
        AppCacheRule(
            id: "arc",
            appName: "Arc Browser",
            bundleIDs: ["company.thebrowser.Browser"],
            domain: .browser,
            targets: [
                CacheRuleTarget(
                    id: "arc-l1-cache",
                    title: "Arc 网页缓存（L1 安全）",
                    relativePattern: "Library/Caches/company.thebrowser.Browser",
                    safetyLevel: .safeL1,
                    impactNote: "临时缓存，不影响 Spaces、书签与登录态"
                )
            ],
            protectedSubstrings: ["Bookmarks", "Cookies", "StorableSidebar"]
        ),

        // MARK: - 开发工具
        AppCacheRule(
            id: "xcode",
            appName: "Xcode 构建缓存",
            bundleIDs: ["com.apple.dt.Xcode"],
            domain: .developer,
            targets: [
                CacheRuleTarget(
                    id: "xcode-l1-deriveddata",
                    title: "Xcode DerivedData 编译产物（L1 安全）",
                    relativePattern: "Library/Developer/Xcode/DerivedData",
                    safetyLevel: .safeL1,
                    impactNote: "清理后下次编译会重新构建，常可一次性释放数 GB 至数十 GB"
                )
            ],
            protectedSubstrings: ["Archives", "UserData"]
        ),
        AppCacheRule(
            id: "dev-pkg-caches",
            appName: "包管理器缓存（Go / npm / pnpm / pip）",
            bundleIDs: [],
            domain: .developer,
            targets: [
                CacheRuleTarget(
                    id: "go-build-cache",
                    title: "Go 编译缓存（go-build）",
                    relativePattern: "Library/Caches/go-build",
                    safetyLevel: .safeL1,
                    impactNote: "Go 增量编译缓存，清理后可安全重建"
                ),
                CacheRuleTarget(
                    id: "pip-cache",
                    title: "Python pip 下载缓存",
                    relativePattern: "Library/Caches/pip",
                    safetyLevel: .safeL1,
                    impactNote: "pip wheel/安装包缓存，不影响已安装虚拟环境"
                ),
                CacheRuleTarget(
                    id: "npm-cache",
                    title: "npm 下载缓存",
                    relativePattern: ".npm/_cacache",
                    safetyLevel: .safeL1,
                    impactNote: "npm 本地包缓存，不影响现有项目 node_modules"
                )
            ],
            protectedSubstrings: [".ssh", ".gitconfig"]
        )
    ]
}
