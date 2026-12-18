# 产品需求文档（PRD）：LumiCleaner

> **文档状态**：Approved v1.2（已定稿）  
> **软件名称**：`LumiCleaner`  
> **目标平台**：macOS 14.0 (Sonoma) 及以上（Apple Silicon & Intel）  
> **技术栈**：Swift 5.10+ / SwiftUI / AppKit / SMAppService  
> **开源协议**：MIT（全新独立开发 / Clean Room，不复用 Pearcleaner 源码）

---

## 1. 产品定位与背景

### 1.1 核心痛点
macOS 用户在长期使用过程中普遍面临以下痛点：
1. **卸载不彻底且常“删不掉”**：直接拖拽 `.app` 到废纸篓会遗留大量 `~/Library/` 和 `/Library/` 文件；老牌工具（如 AppCleaner）在新版 macOS 上经常因 TCC 权限、系统目录权限或后台进程占用导致清理失败。
2. **高频应用缓存膨胀（不卸载但极占空间）**：微信、飞书、企业微信、钉钉、浏览器及开发工具等在日常使用中持续累积数十 GB 缓存与媒体临时文件，用户不敢手动去 `~/Library/Containers` 翻找，怕误删聊天记录或导致账号掉线。
3. **安装包与更新残留堆积**：下载目录堆积大量已用过的 `.dmg` / `.pkg` / `.zip`，软件自动更新包与历史版本目录静默蚕食磁盘。
4. **不敢删、看不懂**：面对晦涩的 Bundle ID 目录（如 `com.xxx.helper`）、插件或 Universal Binary 架构裁剪，普通用户不知道是什么、删了会不会把系统或软件搞坏。
5. **权限配置门槛高**：小白用户面对 macOS 的“完整磁盘访问权限”和管理员提权往往不知所措。

### 1.2 产品愿景
打造一款**原生、安全、懂你的 macOS 开源智能清理工具 —— LumiCleaner**：用原生 SwiftUI 提供媲美系统级的轻量交互，通过 **BYOK（自带大模型 API Key）AI 能力**为每一项清理提供“用途解释 + 清理推荐值”，并配备零门槛权限引导，让新手也能放心地把 Mac 清理干净。

---

## 2. 已确认的核心决策与假设

1. **软件名称与落盘位置**：正式命名为 **`LumiCleaner`**，项目仓库位于 `/Users/wym/dev/creative/LumiCleaner`。
2. **最低系统版本**：定为 **macOS 14.0 (Sonoma)** 及以上，以原生使用 SwiftUI 现代 API、`@Observable`、`SMAppService` 等特性。
3. **分发与正式签名（已确认拥有 Apple Developer 账号）**：
   - 通过 **GitHub Releases（公证 DMG）** 与 **Homebrew Cask** 免费开源分发（不上架 Mac App Store，因沙盒禁止全盘清理与二进制瘦身）；
   - 使用 **Developer ID Application 签名 + Apple 公证（Notarization）**，用户下载可直接打开、升级不丢权限；
   - 提权操作采用官方标准的 **`SMAppService` Privileged Helper + XPC**，仅需首次授权一次，后续无需反复弹密码框。
4. **AI 完全可选 & 控成本触发（已确认方案 A）**：
   - 用户自行配置 OpenAI 兼容协议（含各类中转站）或本地 Ollama 的 API Key；
   - **触发方式**：扫描完成后提供 **“一键 AI 批量分析”** 按钮 + 列表单项点击 **“问 AI”**，配合本地持久化缓存，既可控又省 Token；
   - 未配置 AI 或离线时，全部基础扫描与清理功能 100% 正常工作（回退至本地规则引擎推荐值）。
5. **软件瘦身安全策略（已确认）**：
   - 强制排除系统 SIP 应用与 **Mac App Store（`_MASReceipt`）应用**；
   - 在“一键清理”中**默认不自动勾选**，需用户手动勾选或在设置中开启。
6. **安全第一（默认可逆）**：
   - 普通文件/目录删除默认**移入废纸篓**（给用户后悔药），仅在用户显式选择“彻底删除”或系统权限限制无法移入废纸篓时执行永久删除并二次确认。

---

## 3. 能力模块地图（Capability Map）

本项目包含 10 个单向依赖、可独立测试与交付的能力模块（同步维护于项目根目录 [CAPABILITY_MAP.md](../CAPABILITY_MAP.md)）：

| Module ID | 职责 | 依赖模块 |
| :--- | :--- | :--- |
| `core-foundation` | 文件系统高速并发扫描、路径安全白名单、空间统计、删除/移入废纸篓执行器、SMAppService Helper XPC 接口 | — |
| `permission-guide` | 权限状态实时检测（FDA / Helper）、小白向导式引导 UI、一键跳转系统设置 | `core-foundation` |
| `ai-advisor` | BYOK 模型配置管理（Keychain 存储、中转站兼容）、元数据脱敏、批量/单项 Prompt 编排、推荐值与用途描述、本地缓存 | `core-foundation` |
| `app-uninstaller` | 全来源 App 索引（Homebrew / MAS / 手动）、最近使用时间与总大小统计、排序搜索、关联文件查找与彻底卸载 | `core-foundation`, `ai-advisor` |
| `orphan-cleaner` | 历史卸载残留（孤儿文件）与软件自动更新包/历史版本缓存扫描与清理 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `cache-cleaner` | 不卸载前提下的应用缓存专项清理（微信、飞书、钉钉、浏览器、开发工具及通用 App 缓存），含 L1/L2 安全分级与按时间过滤 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `archive-cleaner` | 安装包（`.dmg`/`.pkg`）与压缩包（`.zip`/`.tar.gz` 等）扫描、创建/最近使用时间分析、关联已装软件识别 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `binary-slimmer` | Mach-O 架构解析、已瘦身智能过滤、非本机架构安全裁剪（`lipo` + 重签名）、节省比例估算与风险拦截 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `memory-optimizer` | 实时内存与内存压力监控、高占用进程展示、非活跃内存释放（`purge`）、可选菜单栏小组件 | `core-foundation` |
| `smart-clean` | 一键综合扫描聚合引擎、按安全级别自动勾选策略、批量清理执行与空间释放成果报告 | `orphan-cleaner`, `cache-cleaner`, `archive-cleaner`, `binary-slimmer`, `ai-advisor` |

**建议构建顺序**：
`core-foundation` → `permission-guide`, `ai-advisor`, `memory-optimizer`（可并行） → `app-uninstaller` → `orphan-cleaner`, `cache-cleaner`, `archive-cleaner`, `binary-slimmer`（可并行） → `smart-clean`

---

## 4. 功能详细需求

### 4.1 权限配置引导（`permission-guide`）
**目标**：让零技术背景的小白用户在 1 分钟内无痛完成 macOS 权限配置，避免出现“扫不到/删不掉”的挫败感。

- **F1.1 首次启动向导（Onboarding）**
  - 分步卡片展示所需权限、用途说明与隐私承诺（“仅在本地扫描，不上传文件内容”）。
  - **步骤 1：完整磁盘访问权限（Full Disk Access）**
    - 自动检测当前是否已授权（通过探测受 TCC 保护路径的元数据可读性）。
    - 提供 **“打开系统设置”** 按钮，一键深链直达 `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`。
    - 界面内置清晰图文/动效示意图，指导用户打开 `LumiCleaner` 开关。
    - 后台低频轮询检测，一旦检测到授权生效，自动点亮绿色勾选状态。
  - **步骤 2：特权助手授权（Privileged Helper）**
    - 说明用于清理 `/Library/` 系统级残留、停止后台守护进程与释放内存，引导用户通过 `SMAppService` 一键授权（Touch ID / 开机密码确认一次即可长期免打扰），也可延后至首次需要提权时再授权。
  - **步骤 3（可选）：配置 AI 助手**
    - 可立即填入 API Key 或点击“稍后在设置中配置”跳过。
- **F1.2 权限状态中心**
  - 主界面侧边栏底部常驻权限状态指示灯；若用户曾跳过授权，点击受限功能时弹出清晰引导卡，而非静默失败或报系统英文错误。

---

### 4.2 应用清理（`app-uninstaller`）
**目标**：全面盘点 Mac 上所有第三方应用，清晰展示“谁最占空间、谁最久没用”，并提供彻底、不留尾巴的卸载体验。

- **F2.1 多来源应用发现与标注**
  - 扫描 `/Applications`、`~/Applications`（含一级子目录），自动排除受 SIP 保护的 `/System/Applications` 系统应用。
  - 自动识别并打标签：
    - **`Homebrew`**：比对 `/opt/homebrew/Caskroom`、`/usr/local/Caskroom` 或解析 Cask 符号链接/元数据；
    - **`App Store`**：检测 `.app/Contents/_MASReceipt/receipt`；
    - **`手动安装`**：其余 DMG 拖拽或 PKG 安装的应用。
- **F2.2 应用信息展示**
  - 列表项展示：高清 App 图标、名称、版本号、来源标签、**占用总空间**（支持展开查看“App 本体 + 关联数据”拆分）、**最近使用时间**。
  - **最近使用时间读取策略**：优先读取 Spotlight 元数据 `kMDItemLastUsedDate`；若无值（例如刚安装从未打开或 Spotlight 未索引），标注为“未使用 / 未知”，并在“最久未用”排序时合理分组显示。
- **F2.3 排序、搜索与筛选**
  - **排序**：按占用空间（大→小 / 小→大）、按最近使用时间（最久未用优先 / 最近使用优先）、按名称（A→Z）。
  - **搜索**：实时模糊搜索（匹配英文名、本地化中文名、Bundle ID、开发者名）。
  - **筛选**：按安装来源（全部 / Homebrew / App Store / 手动安装）快速过滤。
- **F2.4 彻底卸载流程**
  - 点击应用进入详情抽屉/右侧面板，自动扫描该应用在 `~/Library/` 和 `/Library/` 下的所有关联文件（`Application Support`、`Caches`、`Preferences`、`Containers`、`Group Containers`、`Logs`、`Saved Application State`、`LaunchAgents`、`LaunchDaemons`、`WebKit` 等）。
  - 支持用户逐项勾选/取消勾选（例如：仅重装软件时保留配置文件，或连根拔起）。
  - **Homebrew 联动**：对 Homebrew 安装的应用，默认勾选“同步执行 `brew uninstall --cask` 清理 Cask 记录”，防止后续 `brew upgrade` 报错。
  - **进程与服务处理**：卸载前检测该 App 及关联 Helper 是否正在运行，提示并安全终止进程、通过 `launchctl bootout` 卸载关联守护项后再删除文件。
  - **AI 辅助卡片**：点击“问 AI”或批量分析后，展示该软件的中文用途描述及卸载推荐值。

---

### 4.3 历史卸载残留清理（`orphan-cleaner`）
**目标**：专门清理“以前直接拖进废纸篓卸掉的软件留下的孤儿垃圾”以及“软件自动更新残留的历史包”。

- **F3.1 孤儿残留扫描**
  - 并发扫描用户级 `~/Library/` 与系统级 `/Library/` 的高频残留目录。
  - 将目录名/文件名中的 Bundle ID、应用名与当前全量已安装 App 索引及内置 CLI/系统安全白名单进行交叉比对，筛选出无宿主应用的“孤儿项”。
  - **严格安全白名单**：硬编码排除 `com.apple.*`、macOS 系统核心组件、开发工具核心数据（如 `.ssh`、Keychain、Git 配置、Homebrew 本体、Docker 核心镜像目录等）。
- **F3.2 自动更新包与历史版本残留（专项规则）**
  - 内置可扩展 JSON 规则库，重点扫描常见软件的自动更新缓存与旧版本目录：
    - Electron / Sparkle / Squirrel / ShipIt 更新残留缓存（如 `~/Library/Caches/*ShipIt`、`*Updater`）；
    - JetBrains IDE 跨大版本升级遗留的旧版本号配置与缓存目录（保留当前最新版本，标记旧版本）；
    - Homebrew 下载缓存旧包（`~/Library/Caches/Homebrew/downloads`）。
- **F3.3 展示与清理**
  - 展示每条残留项的：推断原软件名、完整路径（支持一键在 Finder 中定位）、分类标签（孤儿残留 / 更新缓存 / 历史版本）、占用大小、最后修改时间、**AI 用途描述与清理推荐值**。

---

### 4.4 应用缓存清理（`cache-cleaner`）⭐ 新增核心模块
**目标**：在**不卸载软件、不丢失聊天记录与账号登录态**的前提下，精准清理微信、飞书等高频软件及通用 App 产生的海量缓存。

- **F4.1 两层扫描体系（专项大户规则 + 通用应用缓存）**
  1. **高频大户专项规则（JSON 规则驱动，可扩展）**：
     - **微信（WeChat）**：兼容微信 3.x（`~/Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/...`）与微信 4.x 新版存储结构（`xwechat_files` 等）；
       - **L1 安全临时缓存（默认可勾选）**：日志（`Log`）、临时目录（`Temp`）、内置浏览器/小程序缓存、崩溃日志、自动更新包缓存；
       - **L2 聊天媒体与接收文件缓存（默认不勾选，供用户按需审阅）**：聊天图片缓存（`Image` / `ImageTemp`）、聊天视频缓存（`Video`）、聊天接收文件（`File`）、语音缓存等；
       - **绝对保护红线（永不扫描、永不触碰）**：聊天记录数据库（`Message/*.db`）、联系人数据库、收藏数据、账号密钥与配置文件。
     - **飞书（Feishu / Lark）**：覆盖 `~/Library/Application Support/LarkShell/`、`~/Library/Caches/com.bytedance.lark*` 等路径；
       - **L1 安全临时缓存（默认可勾选）**：Electron/Chromium 网页缓存（`Cache`、`Code Cache`、`GPUCache`、`Service Worker/CacheStorage`）、日志（`logs`）、崩溃转储、升级包缓存；
       - **L2 本地媒体与离线附件缓存（默认不勾选）**：本地缓存的图片/视频/离线文件（明确提示：消息与云文档保存在云端，清理后重新打开会自动拉取，未另存的本地下载附件请先核对）；
       - **绝对保护红线**：Cookies、Local Storage、登录态凭据与账号配置（避免清理后被迫重新扫码登录）。
     - **其他常见办公/通讯大户（首批规则覆盖）**：企业微信、钉钉、QQ、Slack、Telegram、Discord、Notion；
     - **音乐软件专项规则（首批重点支持）**：网易云音乐（NetEaseMusic）、QQ 音乐、Spotify、Apple Music 媒体缓存、汽水音乐；
       - **L1 安全临时缓存**：日志、专辑封面/歌词缓存、内置网页/Electron 缓存；
       - **L2 在线试听音频缓存（默认不勾选）**：试听过程中生成的无损/高品质音频临时缓存（明确提示：仅清理在线试听缓存，不删除用户手动下载保存到本地曲库的音乐文件）；
       - **保护红线**：账号登录态、自建歌单配置与本地曲库文件。
     - **AI Agent / AI 桌面与编程软件专项规则（首批重点支持）**：Cursor、Claude Desktop、ChatGPT Desktop、Cherry Studio、Windsurf、Antigravity / Antigravity CLI、Claude Code、Codex、Ollama；
       - **L1 安全临时缓存**：Electron/Chromium 网页缓存（`Cache`、`Code Cache`、`GPUCache`）、应用日志（`logs`）、自动更新包缓存（`ShipIt` / `CachedData` / `Updater`）、临时截图与构建缓存；
       - **L2 大体积历史产物缓存（默认不勾选）**：过期临时工作区缓存/附件缓存（Ollama 模型仅做占用展示与引导，不自动勾选删除）；
       - **绝对保护红线**：用户历史对话数据库、自定义 Skills / Rules / Prompts、MCP 配置文件、API Key 与凭据、本地代码仓库。
     - **主流浏览器缓存**：Chrome、Safari、Arc、Edge、Brave（仅清理可安全重建的网页/GPU/代码缓存，**绝不清理书签、历史记录、密码与登录态 Cookie**）；
     - **开发者工具缓存（可选折叠分组）**：Xcode（`DerivedData`、旧 `DeviceSupport`）、Homebrew 缓存、npm / pnpm / yarn / Go build & mod cache / Cargo / pip / Gradle 等。
  2. **通用应用缓存扫描**：
     - 扫描 `~/Library/Caches/` 及沙盒 `~/Library/Containers/*/Data/Library/Caches/` 下所有已安装应用的标准缓存目录，按 App 聚合展示占用大小。
- **F4.2 安全分级与“按时间保留”过滤器**
  - 所有缓存项严格标注两级安全标签：
    - **L1（安全可重建）**：日志、网页缓存、缩略图、临时文件；删后软件自动重建，不影响业务数据与登录态；
    - **L2（媒体/文件缓存）**：如微信/飞书接收的图片、视频、文档附件；
  - 针对 **L2 媒体/文件缓存** 提供 **“保留最近 N 天”时间过滤器**（如：全部 / 仅清 30 天前 / 仅清 90 天前 / 仅清 180 天前），防止误删近期工作刚收到的群文件或图片。
- **F4.3 运行状态检测与友好提示**
  - 清理前检测对应 App（如微信、飞书、Chrome）是否正在运行：
    - 若正在运行，提示“微信/飞书正在运行，建议先退出再清理以避免文件占用或缓存索引异常”，提供 **“优雅退出并清理”** 或 **“跳过该应用”** 按钮。
- **F4.4 AI 辅助与预览**
  - 支持展示每个缓存子项的大小、文件数量、最老/最新文件时间，以及在 Finder 中预览文件夹；
  - 点击“问 AI”或批量分析时，AI 明确告知该缓存目录的用途及清理后的实际影响（如是否影响聊天记录、是否需重新下载、是否会掉登录态），给出推荐值。

---

### 4.5 安装包与压缩包清理（`archive-cleaner`）
**目标**：清理下载后遗忘的 `.dmg`、`.pkg` 安装包及老旧 `.zip` 等压缩包，避免误删重要工作压缩文档。

- **F5.1 扫描范围与类型**
  - **安装包类型**：`.dmg`、`.pkg`、`.mpkg`、`.xip`；
  - **压缩包类型**：`.zip`、`.tar.gz`、`.tgz`、`.tar.bz2`、`.rar`、`.7z`；
  - **默认扫描目录**：`~/Downloads`、`~/Desktop`、`~/Documents`（支持用户自定义增删目录，默认过滤 `< 5 MB` 小文件以减少噪音，阈值可调）。
- **F5.2 关键属性展示**
  - 列表展示：文件名、文件类型图标、所在路径、大小、**创建时间**（`URLResourceKey.creationDateKey`）、**最近使用时间**（优先 `kMDItemLastUsedDate`，回退 `contentAccessDateKey`）。
  - 支持按大小、创建时间、最近使用时间排序，以及按“安装包 / 压缩包”分组筛选。
- **F5.3 智能关联与安全分级**
  - 自动启发式比对：若检测到 `Foo-2.1.dmg` 对应的 `Foo.app` 已安装在 `/Applications`，标记“**应用已安装，安装包可安全清理**”并提高推荐值。
  - 普通 `.zip` 等压缩包（可能是用户资料、合同、项目备份）默认归为**谨慎核对**，不默认自动勾选；结合 AI 根据文件名/时间特征辅助给出清理推荐值与风险提示。

---

### 4.6 软件瘦身 / 架构裁剪（`binary-slimmer`）
**目标**：移除 Universal Binary 应用中本机不需要的 CPU 架构代码（如在 Apple Silicon Mac 上移除 `x86_64`，或在 Intel Mac 上移除 `arm64`），显著释放空间，同时避免破坏软件或重复扫描已瘦身应用。

- **F6.1 精准 Mach-O 分析与“已瘦身不重复提示”机制**
  - 扫描目标应用的 `.app` 内部主可执行文件、`Frameworks`、`Helpers`、`PlugIns` 下的 Mach-O 二进制文件。
  - 通过解析 Mach-O Header（`FAT_MAGIC` / `FAT_CIGAM` / `FAT_MAGIC_64`）获取架构切片及精确字节数。
  - **已瘦身防打扰机制（核心要求）**：
    1. **实时结构判定**：若应用内所有 Mach-O 文件均为单架构（仅含当前本机架构，无冗余切片），直接判定为“已为单架构 / 已瘦身”，**不在可瘦身列表中提示**。
    2. **历史瘦身记录**：本地 SQLite 持久化记录已瘦身 App（`Bundle ID`、`CFBundleShortVersionString`、`CFBundleVersion`、瘦身时间、已节省空间）。版本未变绝不重复打扰；若该 App 后续自动升级重新变为 Universal Binary，再自动恢复提示。
    3. 提供“已瘦身历史”折叠视图，展示已瘦身列表和累计节省空间。
- **F6.2 展示指标**
  - 每个可瘦身应用展示：当前总大小、预计可节省空间大小（MB/GB）、**可节省空间比例（%）**、包含架构（如 `arm64 + x86_64` → 保留 `arm64`）、**AI 瘦身推荐值与兼容性风险说明**。
- **F6.3 安全红线与防崩机制**
  - **强制排除列表（不可瘦身）**：
    - 受 SIP 保护的系统应用；
    - **Mac App Store（MAS）应用**（含 `_MASReceipt`，修改二进制会导致签名/DRM 校验失败闪退）；
    - 运行中的目标应用（提示用户先退出再瘦身）；
    - 已知存在强签名自检或 Rosetta 插件依赖的高风险应用黑名单（支持规则更新）。
  - **执行流程**：瘦身前备份原二进制至临时区 → 调用 `/usr/bin/lipo -thin <current_arch>` 裁剪 → 执行 ad-hoc 重签名（`codesign --force --deep --sign -`）→ 校验二进制完整性后清除临时备份。

---

### 4.7 AI 能力接入（`ai-advisor`）
**目标**：通过用户自带的大模型 API（BYOK），为整个清理流程赋能“看得懂、判得准、不误删”的智能辅助。

- **F7.1 模型配置（支持官方、中转站与本地 Ollama）**
  - **协议支持**：OpenAI 兼容协议（覆盖 OpenAI、DeepSeek、OpenRouter、硅基流动、One-API / New-API 等各类中转站）及本地 Ollama（`http://localhost:11434/v1`）。
  - **配置项**：`Base URL`、`API Key`（加密存储于 **macOS Keychain**，绝不明文落盘）、`Model ID`（支持手动填写或通过 `/models` 拉取）。
  - **测试连接**：内置“测试连接”按钮，展示连通状态、响应耗时（ms）及错误排查建议。
- **F7.2 两大核心 AI 能力**
  1. **清理推荐值（AI Clean Score）**：
     - 输出结构化 JSON：`score`（0–100）、`level`（`安全推荐 80-100` / `建议确认 50-79` / `谨慎保留 20-49` / `不建议清理 0-19`）、`reason`（简洁中文理由）、`risk_warning`（如有）。
  2. **软件/插件/缓存/残留用途描述（What is this?）**：
     - 针对任意应用、后台守护项（`LaunchAgent`/`LaunchDaemon`）、插件、缓存子目录或晦涩的 `Library` 路径，用通俗中文解释：**它是什么、属于谁、删掉后会有什么影响**。
- **F7.3 触发方式、脱敏与省 Token 策略（已确认方案 A）**
  - **触发机制**：各功能页扫描完成后，提供 **“一键 AI 批量分析”** 按钮（仅对未命中本地缓存的条目合并 Batch 请求），同时每条记录右侧提供 **“问 AI”** 图标支持按需单条查询。
  - **严格脱敏**：**只发送元数据**（应用名、Bundle ID、脱敏路径如 `~/Library/Caches/xxx`、缓存分类、大小、时间戳、架构信息），**绝不读取或发送任何文件内容、聊天内容、用户真实用户名或个人隐私**。
  - **缓存与降级**：结果按特征键缓存到本地 SQLite（默认 30 天有效，支持手动刷新/清空）；未配置 Key 或断网时自动无感回退本地规则引擎评分。

---

### 4.8 一键清理（`smart-clean`）
**目标**：提供首页核心入口，综合扫描全部可清理维度，默认只勾选安全项，一键释放空间并直观展示战果。

- **F8.1 综合扫描聚合**
  - 并发调度以下维度扫描，实时更新总可释放空间：
    1. **历史卸载残留 & 自动更新包缓存**（`orphan-cleaner`）；
    2. **应用缓存**（`cache-cleaner`：含微信/飞书/浏览器/通用 App 的 L1 临时缓存与 L2 媒体缓存分组）；
    3. **安装包与压缩包**（`archive-cleaner`）；
    4. **（可选开关，默认关闭）软件瘦身**（`binary-slimmer`）。
- **F8.2 安全分级默认勾选策略**
  - **默认自动勾选**：
    - 规则确认的孤儿缓存、软件自动更新残留包；
    - 应用缓存中的 **L1 安全临时缓存**（不含 L2 聊天图片/视频/接收文件）；
    - 对应 App 已安装的 `.dmg` / `.pkg` 安装包；
  - **默认不勾选（清晰列出供用户展开审阅）**：
    - 微信/飞书等 **L2 聊天媒体与接收文件缓存**；
    - 普通 `.zip` 等压缩包；
    - 含用户配置的孤儿目录；
    - 软件瘦身项。
- **F8.3 清理执行与效果报告**
  - 清理前展示汇总确认（选中项数、预计释放总空间、正在运行需退出的软件提醒）。
  - 清理中实时展示当前处理项、进度条与“取消剩余项”按钮。
  - **清理完成成果卡片**：
    - 醒目展示：**本次共释放空间（如 `18.62 GB`）**、清理项目数；
    - 各维度空间释放占比条形图（历史残留 / 应用缓存 / 安装包 / 软件瘦身）；
    - 失败项清单与原因（支持一键重试）；
    - 持久化清理历史记录，首页展示“累计已释放 XX GB”。

---

### 4.9 内存清理与监控（`memory-optimizer`）
**目标**：直观呈现 Mac 实时内存与内存压力状态，在内存压力升高时提供一键释放非活跃内存的能力。

- **F9.1 实时内存监控**
  - 通过 Mach Kernel API（`host_statistics64` / `vm_statistics64`）与 `sysctl` 采集：总内存、已使用、可用内存、活跃（Active）、核心联动（Wired）、压缩（Compressed）、非活跃/缓存（Inactive / Purgeable）、Swap 使用量，以及**系统内存压力等级（正常-绿 / 警告-黄 / 危急-红）**。
  - 展示内存占用 **Top 10 应用/进程**，支持一键温和退出高占用空闲应用。
- **F9.2 非活跃内存释放**
  - **手动清理**：主界面或可选菜单栏小组件提供“清理内存”按钮。
  - **压力提醒**：当内存压力进入“警告/危急”状态（或超过用户设定阈值）时，发送本地系统通知提醒用户一键释放。
  - **执行与反馈**：通过已授权的 `SMAppService` 特权 Helper 执行 `/usr/sbin/purge` 释放磁盘缓存与非活跃页；清理后展示**前后对比**（如：`释放 3.4 GB 非活跃内存，可用内存 2.0 GB → 5.4 GB`），内置 30 秒冷却防抖提示。
- **F9.3 可选菜单栏常驻模式**
  - 支持在设置中开启“在菜单栏显示内存压力/快捷清理入口”（默认可关闭）。

---

## 5. 非功能需求与技术架构

### 5.1 技术栈与关键 API
| 层次 | 选型与说明 |
| :--- | :--- |
| 语言与 UI | Swift 5.10+、SwiftUI（主界面）、AppKit（图标 `NSWorkspace`、拖拽、菜单栏 `NSStatusItem`） |
| 并发与扫描 | Swift Concurrency（`async/await`、`TaskGroup`）+ 高速文件系统遍历（`FileManager` / `getattrlistbulk`） |
| 元数据与二进制 | Spotlight `MDItem`（最近使用时间）、Mach-O Header 解析 + `/usr/bin/lipo` + `/usr/bin/codesign` |
| 提权与签名 | Developer ID 签名 + Apple 公证 + `SMAppService.daemon`（Privileged Helper + XPC 签名校验） |
| 内存监控 | Darwin `host_statistics64`、`proc_pidinfo`、`sysctl`、`/usr/sbin/purge` |
| 存储与安全 | SQLite（AI 缓存、瘦身记录、清理历史）、Security Framework（Keychain 存 API Key） |
| 网络请求 | 原生 `URLSession`（零重型网络依赖，支持 OpenAI 兼容 JSON） |

### 5.2 项目目录结构
```text
LumiCleaner/
├── CAPABILITY_MAP.md           # 模块能力地图索引
├── LumiCleaner.xcodeproj       # Xcode 工程（含主 App、Privileged Helper、Unit Tests 三个 Target）
├── App/                        # 应用入口、主窗口、侧边栏导航、菜单栏控制
├── Core/                       # core-foundation：扫描引擎、白名单、删除器、XPC 协议与客户端
├── Helper/                     # Privileged Helper（受控提权删除 / launchctl / purge）
├── Modules/
│   ├── PermissionGuide/        # 权限检测与小白向导
│   ├── AIAdvisor/              # BYOK 配置、Keychain、脱敏、批量/单项 Prompt 与缓存
│   ├── AppUninstaller/         # 应用索引、排序搜索、Homebrew/MAS 识别与彻底卸载
│   ├── OrphanCleaner/          # 历史卸载残留与自动更新包规则引擎
│   ├── CacheCleaner/           # 微信/飞书等应用缓存专项清理与通用缓存扫描
│   ├── ArchiveCleaner/         # 安装包与压缩包扫描分析
│   ├── BinarySlimmer/          # Mach-O 解析、已瘦身过滤、lipo 裁剪与重签
│   ├── MemoryOptimizer/        # 实时内存统计、进程列表与非活跃内存释放
│   └── SmartClean/             # 一键综合扫描、安全策略与成果报告
├── Resources/
│   └── Rules/                  # 安全白名单、微信/飞书等缓存规则、瘦身排除名单、更新包规则（JSON）
├── Tests/                      # 单元测试（白名单、路径穿越防护、缓存分级规则、Mach-O 解析、脱敏、AI 解析）
└── docs/
    └── PRD.md                  # 本产品需求文档
```

### 5.3 安全边界（Boundaries）
- **Always Do（必须做到）**：
  - 所有删除路径执行前必须通过**路径规范化（解析符号链接）与系统白名单双重校验**；
  - Privileged Helper 的 XPC 接口仅接受受控的原子操作指令，并校验调用方代码签名（Team ID + Bundle ID），绝不暴露任意 Shell 执行接口；
  - 缓存清理对微信/飞书等通讯软件执行**数据库与登录态绝对黑名单保护**，严禁误删聊天记录与账号凭据；
  - 默认优先移入废纸篓；对不可逆操作（彻底删除、二进制瘦身）必须有明确提示；
  - AI 请求发送前强制执行路径与用户名脱敏；
  - 核心引擎（路径匹配、白名单、缓存分级规则、Mach-O 解析、已瘦身判定、脱敏逻辑）必须具备单元测试覆盖。
- **Ask First（涉及以下变更前先确认）**：
  - 引入第三方 Swift Package 依赖；
  - 修改特权 Helper 权限范围或 XPC 协议；
  - 调整默认自动勾选的安全分级阈值或通讯软件缓存清理路径规则。
- **Never Do（严禁触碰）**：
  - 严禁触碰 `/System`、`/usr`、`/bin`、`/sbin`、SIP 保护目录及 `com.apple.*` 系统核心数据；
  - 严禁触碰微信 `Message/*.db` 聊天记录数据库、飞书登录态凭据、音乐软件用户本地曲库、AI Agent 会话记录/Skills/MCP/密钥配置以及浏览器书签/密码/Cookie；
  - 严禁对 Mac App Store（`_MASReceipt`）应用执行二进制瘦身；
  - 严禁将用户 API Key 明文写入文件或打印到日志；
  - 严禁在 AI 请求中读取并上传用户的任何文件内容或聊天内容；
  - 严禁复制粘贴 Pearcleaner 或其他带非自由许可证项目的源代码。

---

## 6. 核心验收标准（Success Criteria）

1. **性能指标**：
   - 应用列表冷扫描（100+ 已安装应用）在 **≤ 1.5 秒**内完成基本列表渲染，关联空间异步流式更新不卡顿主线程；
   - 一键综合扫描（常规 512GB SSD 环境）在 **≤ 5 秒**内完成基础结果返回；
   - 空闲状态下 App 内存占用 **< 80 MB**，CPU 占用 **< 1%**。
2. **准确性与安全性**：
   - 能准确区分 Homebrew、App Store、手动安装三类应用；
   - 微信/飞书缓存清理后，应用可正常启动，**聊天记录完整保留、账号无需重新扫码登录**，且 L2 媒体缓存支持按时间范围（30/90/180 天前）精准筛选；
   - 已瘦身（单架构）应用重复扫描时 **0 误报、不重复提示**；
   - 触发白名单保护路径时 100% 拦截，无路径穿越误删漏洞；
   - 通过 `SMAppService` Helper 提权清理 `/Library/` 系统残留与执行内存 `purge` 成功且无需反复输入密码。
3. **AI 接入可用性**：
   - 支持配置 OpenAI 官方、第三方中转站（自定义 Base URL）及本地 Ollama，测试连接正常；
   - 方案 A（批量分析 + 单项问 AI + 本地缓存）工作正常，二次查看命中缓存不重复消耗 Token；
   - 断网或未配置 API Key 时，全部核心清理功能 100% 正常可用；
   - 审计确认 AI 请求体中不含真实系统用户名及任何文件内容。
4. **小白权限体验**：
   - 未授予 FDA 权限时启动，向导可在 3 步内完成跳转与自动状态识别，授权后界面自动刷新解锁完整扫描能力。

---

## 7. 变更记录

- **v1.0**：初稿完成核心 8 大功能与命名候选方案。
- **v1.1**：定名 `LumiCleaner`，明确 Apple Developer 正式签名 + `SMAppService` Helper 路线、AI 方案 A（按需批量/单项 + 本地缓存）、软件瘦身默认不勾选策略，新增 `cache-cleaner`（微信/飞书等不卸载清缓存）。
- **v1.2（Approved）**：确认 `cache-cleaner` 的 L1/L2 分级与保护红线，首批专项缓存规则补充**音乐软件**与 **AI Agent 软件**。
