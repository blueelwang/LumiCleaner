# Task List: LumiCleaner

> **关联计划**：[tasks/plan.md](./plan.md)  
> **对应 PRD**：[docs/PRD.md](../docs/PRD.md)  
> **构建原则**：自底向上按依赖推进、垂直切片交付、每个任务触碰 ≤ 5 个文件、每阶段设置验证 Checkpoint。

---

## Phase 1: 工程底座与安全核心（`core-foundation`）

### Task 1: 初始化 Git 仓库与 `Packages/LumiCore` 模块骨架
**Description:** 在 `/Users/wym/dev/creative/LumiCleaner` 初始化 Git 仓库、MIT `LICENSE`、`.gitignore`，并创建本地 Swift Package `Packages/LumiCore/Package.swift`，声明按 `CAPABILITY_MAP.md` 划分的单向依赖 Targets 与测试 Targets 占位文件。

**Acceptance criteria:**
- [x] `Packages/LumiCore/Package.swift` 声明 macOS 14+ 平台与全部单向依赖模块，无循环依赖
- [x] `swift build --package-path Packages/LumiCore` 与 `swift test --package-path Packages/LumiCore` 均成功通过
- [x] 根目录存在合法的 MIT `LICENSE` 与 Swift/Xcode `.gitignore`

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 检查 `git status` 干净，目录符合 `CAPABILITY_MAP.md`

**Dependencies:** None

**Files likely touched:**
- `.gitignore`
- `LICENSE`
- `Packages/LumiCore/Package.swift`
- `Packages/LumiCore/Sources/CoreFoundation/CoreModule.swift`
- `Packages/LumiCore/Tests/CoreFoundationTests/CoreModuleTests.swift`

**Estimated scope:** Medium (4–5 files + 极简模块占位)

---

### Task 2: 实现路径安全白名单校验器与高速并发目录扫描器
**Description:** 在 `CoreFoundation` 中实现 `PathSafetyValidator`（规范化路径、解析符号链接、阻断 `/System`、`/usr`、`/bin`、`com.apple.*` 及自定义黑名单）与 `FileScanner`（基于并发遍历精确计算目录占用大小与文件数，避免符号链接死循环）。

**Acceptance criteria:**
- [x] `PathSafetyValidator` 100% 拦截系统保护目录、`..` 路径穿越与指向系统目录的符号链接
- [x] `FileScanner` 支持异步取消（Task Cancellation）并准确统计嵌套目录总字节数与文件数
- [x] 单元测试覆盖路径穿越、符号链接逃逸、系统白名单与并发目录统计场景

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter LumiCoreFoundationTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 审查白名单规则列表是否覆盖全部 PRD 5.3 安全红线

**Dependencies:** Task 1

**Files likely touched:**
- `Packages/LumiCore/Sources/CoreFoundation/PathSafetyValidator.swift`
- `Packages/LumiCore/Sources/CoreFoundation/FileScanner.swift`
- `Packages/LumiCore/Sources/CoreFoundation/CleanItemModels.swift`
- `Packages/LumiCore/Tests/CoreFoundationTests/PathSafetyValidatorTests.swift`
- `Packages/LumiCore/Tests/CoreFoundationTests/FileScannerTests.swift`

**Estimated scope:** Medium (5 files)

---

### Task 3: 实现安全删除器、XPC 提权协议与 SQLite 存储底座
**Description:** 在 `CoreFoundation` 中定义统一清理执行器 `SafeFileRemover`（默认移入废纸篓 `FileManager.trashItem`，受限路径回退至 `PrivilegedActionExecutor` 协议）、定义主 App 与 Helper 共享的 `HelperXPCProtocol`，并基于系统原生 `libsqlite3` 实现轻量线程安全存储层 `LocalDatabase`。

**Acceptance criteria:**
- [x] `SafeFileRemover` 删除前强制调用 `PathSafetyValidator`，被拦截路径返回明确安全错误而不执行任何文件系统写操作
- [x] `SafeFileRemover` 默认移入废纸篓，并准确返回实际释放字节数与单条成功/失败结果
- [x] `LocalDatabase` 支持建表迁移、事务读写，单元测试在临时目录完成增删改查验证

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter LumiCoreFoundationTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 核对 `HelperXPCProtocol` 不包含任何任意命令执行接口

**Dependencies:** Task 2

**Files likely touched:**
- `Packages/LumiCore/Sources/CoreFoundation/SafeFileRemover.swift`
- `Packages/LumiCore/Sources/CoreFoundation/HelperXPCProtocol.swift`
- `Packages/LumiCore/Sources/CoreFoundation/LocalDatabase.swift`
- `Packages/LumiCore/Tests/CoreFoundationTests/SafeFileRemoverTests.swift`
- `Packages/LumiCore/Tests/CoreFoundationTests/LocalDatabaseTests.swift`

**Estimated scope:** Medium (5 files)

---

## Checkpoint 1: Foundation 底座验证
- [x] `swift test --package-path Packages/LumiCore` 全部通过（22/22 passed）
- [x] 路径安全白名单与符号链接防逃逸测试 100% 通过
- [x] 确认基础数据模型与协议设计无遗漏后进入 Phase 2

---

## Phase 2: 原生桌面骨架、权限向导与内存优化（`permission-guide` + `memory-optimizer`）

### Task 4: 搭建 `LumiCleaner.xcodeproj` 原生 SwiftUI 宿主工程与主导航框架
**Description:** 创建原生 macOS SwiftUI Xcode 工程，链接本地 `Packages/LumiCore`，实现侧边栏 8 大功能模块导航框架（一键清理、应用清理、历史残留、应用缓存、安装包/压缩包、软件瘦身、内存优化、设置/AI 配置）与基础设计系统组件。

**Acceptance criteria:**
- [x] `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner build` 编译零错误
- [x] 主窗口采用原生 macOS `NavigationSplitView` 布局，支持深色/浅色模式自适应
- [x] 侧边栏所有页面切换流畅，底部预留权限状态指示器入口

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 本地运行 `LumiCleaner.app`，验证窗口尺寸、导航切换与图标渲染正常

**Dependencies:** Task 3

**Files likely touched:**
- `LumiCleaner.xcodeproj/project.pbxproj`
- `App/LumiCleanerApp.swift`
- `App/MainWindowView.swift`
- `App/SidebarNavigation.swift`
- `App/Info.plist`

**Estimated scope:** Medium (5 files)

---

### Task 5: 实现权限状态检测与小白向导式配置引导（`permission-guide`）
**Description:** 实现完整磁盘访问权限（FDA）实时探测服务、系统设置深链跳转、后台轮询刷新逻辑，以及首次启动 3 步式小白引导向导（FDA 权限 → 特权助手 → 可选 AI 配置）与侧边栏权限状态中心。

**Acceptance criteria:**
- [x] 能准确检测当前进程是否已获得 Full Disk Access 权限
- [x] 点击“打开系统设置”可直达 macOS 隐私与安全性中的“完整磁盘访问权限”页面
- [x] 授权生效后向导自动轮询刷新状态为已授权；允许跳过并在受限页给出友好提示卡

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 在未授权与已授权两种状态下启动 App，验证向导跳转与自动状态刷新

**Dependencies:** Task 4

**Files likely touched:**
- `Modules/PermissionGuide/PermissionStatusService.swift`
- `Modules/PermissionGuide/OnboardingWizardView.swift`
- `Modules/PermissionGuide/PermissionCenterSheet.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

### Task 6: 实现 `LumiCleanerHelper`（`SMAppService` 特权助手）
**Description:** 在 Xcode 工程中新增 `LumiCleanerHelper` Daemon Target 与 LaunchDaemon plist，实现 XPC 服务端监听、调用方代码签名（Team ID + Bundle ID）校验，以及受控的原子提权操作（提权删除、`launchctl bootout`、`/usr/sbin/purge`），并在主 App 侧实现 `SMAppService` 注册与 XPC 客户端。

**Acceptance criteria:**
- [x] Helper 端严格校验调用方代码签名，拒绝未签名或不匹配 Bundle ID/Team ID 的连接
- [x] Helper 端在执行删除前再次调用 `PathSafetyValidator` 阻断非法路径
- [x] 主 App 可通过 `SMAppService` 检测 Helper 安装状态并触发授权安装

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 使用开发者证书签名运行，验证 Helper 注册、XPC ping 及 `purge` 调用正常

**Dependencies:** Task 3, Task 4

**Files likely touched:**
- `Helper/main.swift`
- `Helper/HelperToolListener.swift`
- `Helper/ClientSignatureVerifier.swift`
- `Helper/com.lumicleaner.helper.plist`
- `Core/PrivilegedHelperClient.swift`

**Estimated scope:** Medium (5 files)

---

### Task 7: 实现实时内存与压力监控引擎、仪表盘 UI 及可选菜单栏模式（`memory-optimizer`）
**Description:** 在 `LumiCore` 的 `MemoryOptimizer` 中基于 Mach VM API（`host_statistics64`、`sysctl`、`proc_pidinfo`）采集物理内存细分指标、系统内存压力等级与 Top 10 内存占用进程；在 App 中实现实时内存仪表盘、一键释放非活跃内存（含 30 秒冷却与前后对比）、高压力通知提醒及可选菜单栏小组件。

**Acceptance criteria:**
- [x] 准确读取总内存、活跃/联动/压缩/非活跃内存、Swap 与系统内存压力（正常/警告/危急）
- [x] 展示 Top 10 高占用应用并支持温和退出（`NSRunningApplication.terminate()`）
- [x] 点击“清理内存”通过 Helper 执行 `purge`，展示释放前后对比并生效 30 秒防抖提示；支持开关菜单栏状态显示

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter MemoryOptimizerTests`
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 与 macOS“活动监视器”核对内存压力与主要指标趋势一致，验证清理前后对比与菜单栏开关

**Dependencies:** Task 4, Task 6

**Files likely touched:**
- `Packages/LumiCore/Sources/MemoryOptimizer/MemoryMetricsReader.swift`
- `Packages/LumiCore/Sources/MemoryOptimizer/ProcessMemoryReader.swift`
- `Packages/LumiCore/Tests/MemoryOptimizerTests/MemoryMetricsReaderTests.swift`
- `Modules/MemoryOptimizer/MemoryDashboardView.swift`
- `App/MenuBarController.swift`

**Estimated scope:** Medium (5 files)

---

## Checkpoint 2: 桌面骨架、权限与内存优化验收
- [x] `swift test`（25/25 passed）与 `xcodebuild`（App + Helper 嵌入）全通过
- [x] 小白权限引导可顺畅打开系统设置并识别状态
- [x] 内存仪表盘、Top 进程展示与非活跃内存释放端到端接入完成
- [ ] 与用户确认视觉风格与交互体验后进入 Phase 3

---

## Phase 3: AI 能力底座（`ai-advisor`）

### Task 8: 实现 BYOK 模型配置管理、Keychain 存储与连接测试
**Description:** 在 `LumiCore` 的 `AIAdvisor` 中实现 `AIProviderConfig` 模型（支持 OpenAI 官方、中转站自定义 `Base URL`、本地 Ollama）、`KeychainSecretStore`（使用 Security Framework 安全存取 API Key，绝不明文落盘）及 `OpenAICompatibleClient`（支持 `/models` 拉取与连接连通性延迟测试）。

**Acceptance criteria:**
- [x] API Key 仅存储在 macOS Keychain，普通配置中无任何明文密钥
- [x] 支持自定义 `Base URL`（正确拼接 `/v1/chat/completions` 与 `/v1/models`，兼容末尾有无斜杠）
- [x] 单元测试使用模拟 `URLProtocol` 验证连接测试成功、401 鉴权失败、超时与 `/models` 解析

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter AIAdvisorTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 确认日志与配置文件中无 API Key 泄露

**Dependencies:** Task 3

**Files likely touched:**
- `Packages/LumiCore/Sources/AIAdvisor/AIProviderConfig.swift`
- `Packages/LumiCore/Sources/AIAdvisor/KeychainSecretStore.swift`
- `Packages/LumiCore/Sources/AIAdvisor/OpenAICompatibleClient.swift`
- `Packages/LumiCore/Tests/AIAdvisorTests/OpenAICompatibleClientTests.swift`

**Estimated scope:** Medium (4 files)

---

### Task 9: 实现元数据脱敏器、SQLite 缓存与批量/单项结构化分析引擎
**Description:** 实现 `MetadataSanitizer`（将 `/Users/<username>` 脱敏为 `~`，剥离任何非元数据字段）、`AIAdviceCache`（基于 `LocalDatabase` 按特征哈希缓存 30 天）与 `AIAdvisorService`（方案 A：支持单条“问 AI”与多条 Batch 合并请求，解析推荐值 JSON + 容错提取 + 未配置/离线时自动回退本地规则评分）。

**Acceptance criteria:**
- [x] 脱敏单测证明请求 Payload 中绝对不含系统用户名与任何文件内容
- [x] 相同特征项二次查询直接命中本地 SQLite 缓存，不发网络请求
- [x] 模型返回带 Markdown 包裹的 JSON 或超时/断网时，服务稳定解析或优雅降级为本地规则推荐值

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter AIAdvisorTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 打印脱敏后的示例请求 Payload 做人工隐私审计

**Dependencies:** Task 8

**Files likely touched:**
- `Packages/LumiCore/Sources/AIAdvisor/MetadataSanitizer.swift`
- `Packages/LumiCore/Sources/AIAdvisor/AIAdviceCache.swift`
- `Packages/LumiCore/Sources/AIAdvisor/AIAdvisorService.swift`
- `Packages/LumiCore/Tests/AIAdvisorTests/MetadataSanitizerTests.swift`
- `Packages/LumiCore/Tests/AIAdvisorTests/AIAdvisorServiceTests.swift`

**Estimated scope:** Medium (5 files)

---

### Task 10: 实现 AI 设置页与通用“问 AI / 批量分析”可复用 UI 组件
**Description:** 在主 App 中构建 AI 模型配置设置页（预设模板快捷填入、自定义 Base URL / Model、拉取模型列表、测试连接、清空缓存开关）以及供后续所有清理模块复用的 `AIScoreBadge`、`AIExplainPopover` 和“一键 AI 批量分析”工具栏按钮。

**Acceptance criteria:**
- [x] 用户可在设置页配置任意 OpenAI 兼容中转站或本地 Ollama 并点击测试连接看到耗时与结果
- [x] 未配置 AI 时，清理模块仍展示本地规则推荐值并提供轻量“配置 AI 获取深度说明”引导
- [x] `AIScoreBadge` 清晰区分 4 档颜色（80-100 绿 / 50-79 蓝 / 20-49 橙 / 0-19 红）并支持悬停/点击展开中文理由与风险提示

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 配置测试中转站或本地 Ollama，验证“测试连接”与缓存清理 UI 流程

**Dependencies:** Task 4, Task 9

**Files likely touched:**
- `Modules/AIAdvisor/AISettingsView.swift`
- `Modules/AIAdvisor/AIScoreBadge.swift`
- `Modules/AIAdvisor/AIExplainPopover.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

## Checkpoint 3: AI 能力底座验收
- [x] `AIAdvisorTests`（脱敏、缓存、JSON 容错、离线降级）全部通过（33/33 total tests passed）
- [x] `xcodebuild` 全量编译通过，AI 设置页与可复用徽章/解释弹窗已接入
- [ ] 实测中转站 / Ollama 连通后进入 Phase 4

---

## Phase 4: 应用清理核心（`app-uninstaller`）

### Task 11: 实现全来源应用索引引擎（Homebrew / MAS / 手动）
**Description:** 在 `LumiCore` 的 `AppUninstaller` 中实现 `AppInventoryScanner`，扫描 `/Applications` 与 `~/Applications`（排除系统受保护应用），解析 `Info.plist`，识别安装来源（检测 `_MASReceipt` 判 MAS，比对 `/opt/homebrew/Caskroom` & `/usr/local/Caskroom` 判 Homebrew Cask，其余判手动安装），读取 Spotlight `kMDItemLastUsedDate` 及并发计算 `.app` 本体大小。

**Acceptance criteria:**
- [x] 准确识别 Homebrew、App Store、手动安装三类应用来源并提取 `Bundle ID`、版本、图标路径
- [x] 优先读取 `kMDItemLastUsedDate`，缺失时返回 `nil`（前端标注“未使用/未知”）
- [x] 100+ 应用冷扫描基本列表构建在 1.5 秒内完成，具备单元测试覆盖来源分类与排序逻辑

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter AppUninstallerTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [ ] Manual check: 对比本机 `brew list --cask` 与扫描结果核对准确率

**Dependencies:** Task 2

**Files likely touched:**
- `Packages/LumiCore/Sources/AppUninstaller/InstalledAppModel.swift`
- `Packages/LumiCore/Sources/AppUninstaller/AppInventoryScanner.swift`
- `Packages/LumiCore/Sources/AppUninstaller/HomebrewCaskDetector.swift`
- `Packages/LumiCore/Tests/AppUninstallerTests/AppInventoryScannerTests.swift`

**Estimated scope:** Medium (4 files)

---

### Task 12: 实现应用关联残留扫描器与彻底卸载执行器
**Description:** 实现 `AppRelatedFilesFinder`（基于 Bundle ID、应用名、开发商前缀检索 `~/Library/` 与 `/Library/` 全部关联目录、容器、偏好设置与 LaunchAgents/Daemons）与 `AppUninstallExecutor`（卸载前检测并安全终止进程、`launchctl bootout`、Homebrew Cask 联动卸载、调用 `SafeFileRemover` 彻底清理）。

**Acceptance criteria:**
- [x] 能准确归集某个 App 的本体 + 全部关联文件并按分类展示各自占用空间
- [x] 卸载前检测目标 App 正在运行并安全终止；对 `/Library/` 与 `LaunchDaemons` 项自动走 Helper 提权处理
- [x] 对 Homebrew 来源应用可选联动执行 `brew uninstall --cask`，保持 Homebrew 状态一致

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter AppUninstallerTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 使用一个测试 App（含模拟 `Application Support`/`Caches` 残留）验证关联发现准确无误删

**Dependencies:** Task 3, Task 11

**Files likely touched:**
- `Packages/LumiCore/Sources/AppUninstaller/AppRelatedFilesFinder.swift`
- `Packages/LumiCore/Sources/AppUninstaller/AppUninstallExecutor.swift`
- `Packages/LumiCore/Tests/AppUninstallerTests/AppRelatedFilesFinderTests.swift`

**Estimated scope:** Medium (3 files)

---

### Task 13: 实现应用清理主视图与卸载详情抽屉 UI
**Description:** 实现应用清理界面：展示高清应用图标、来源标签、总占用空间、最近使用时间；支持按空间/最近使用时间/名称排序、按来源筛选与实时模糊搜索；点击应用展开右侧关联文件清单（支持逐项勾选、查看 AI 描述/推荐值）并执行彻底卸载与结果反馈。

**Acceptance criteria:**
- [x] 列表支持按大小（升/降序）、最近使用时间（最久未用优先/最近使用优先）排序及实时搜索
- [x] 关联文件异步计算不阻塞主线程滚动；勾选变动实时刷新预计释放空间
- [x] 集成“一键 AI 批量分析”与单项“问 AI”，展示软件用途与卸载建议

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 实际运行浏览本机全部应用，验证排序、搜索、来源标签、关联文件展开与 AI 说明卡片

**Dependencies:** Task 10, Task 12

**Files likely touched:**
- `Modules/AppUninstaller/AppUninstallerView.swift`
- `Modules/AppUninstaller/AppUninstallerViewModel.swift`
- `Modules/AppUninstaller/AppDetailDrawerView.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

## Checkpoint 4: 应用清理核心验收
- [x] `AppUninstallerTests` 全部通过（37/37 total tests passed）
- [x] `xcodebuild` 全量编译通过，三类安装来源识别与排序搜索 UI 已接入
- [x] 关联文件查找与模拟卸载闭环验证通过

---

## Phase 5: 四大专项清理引擎（可并行切片）

### Task 14: 实现历史卸载残留与自动更新包扫描引擎（`orphan-cleaner`）
**Description:** 在 `LumiCore` 的 `OrphanCleaner` 中实现 `OrphanLeftoverScanner`（将 `~/Library` 与 `/Library` 目录项与 `AppInventoryScanner` 索引及系统/CLI 白名单交叉比对识别孤儿残留）与 `UpdaterResidueScanner`（内置 JSON 规则扫描 Sparkle/Squirrel/ShipIt 更新缓存、JetBrains 旧版本目录与 Homebrew 旧下载缓存）。

**Acceptance criteria:**
- [x] 严格排除 `com.apple.*`、当前已安装应用及内置 CLI/系统安全白名单，零误报系统目录
- [x] 能正确识别 JetBrains 多版本目录中仅标记旧版本而保留当前最新版本
- [x] 单元测试覆盖孤儿判定、白名单保护与自动更新包规则匹配

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter OrphanCleanerTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [ ] Manual check: 在本机执行 Dry-Run 扫描，人工抽检前 20 条孤儿与更新包结果确认无误判

**Dependencies:** Task 11

**Files likely touched:**
- `Packages/LumiCore/Sources/OrphanCleaner/OrphanLeftoverScanner.swift`
- `Packages/LumiCore/Sources/OrphanCleaner/UpdaterResidueScanner.swift`
- `Packages/LumiCore/Sources/OrphanCleaner/Resources/updater_rules.json`
- `Packages/LumiCore/Tests/OrphanCleanerTests/OrphanCleanerTests.swift`

**Estimated scope:** Medium (4 files)

---

### Task 15: 实现历史卸载残留清理 UI
**Description:** 构建历史卸载残留清理页面，按分类（孤儿残留 / 自动更新包 / 历史版本）展示推断原软件、脱敏路径、占用空间与最后修改时间；支持一键在 Finder 定位、AI 批量/单项用途解释与清理推荐值、以及批量安全清理。

**Acceptance criteria:**
- [x] 清晰区分孤儿残留与更新包缓存，高安全项与待核对项视觉明确区分
- [x] 支持全选/反选、Finder 定位、调用 AI 解释晦涩 Bundle ID 路径的用途
- [x] 清理后实时更新释放空间统计并展示失败项明细

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 实测扫描并点击“问 AI”查看孤儿目录的中文用途说明

**Dependencies:** Task 10, Task 14

**Files likely touched:**
- `Modules/OrphanCleaner/OrphanCleanerView.swift`
- `Modules/OrphanCleaner/OrphanCleanerViewModel.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Small (3 files)

---

### Task 16: 实现应用缓存专项规则库与扫描引擎（`cache-cleaner`）
**Description:** 在 `LumiCore` 的 `CacheCleaner` 中编写声明式 JSON 缓存规则库（覆盖微信 3.x/4.x、飞书、企微/钉钉/QQ/Slack/Telegram、音乐软件[网易云/QQ音乐/Spotify/Apple Music/汽水音乐]、AI Agent 软件[Cursor/Claude/ChatGPT/Cherry Studio/Windsurf/Antigravity/Claude Code/Codex/Ollama]、主流浏览器及开发工具缓存）与扫描引擎，实现 L1/L2 安全分级、L2 按天数保留过滤（30/90/180 天前）、通用 `Caches` 聚合与红线绝对保护。

**Acceptance criteria:**
- [x] 保护红线测试 100% 阻断微信 `Message/*.db`、飞书登录态、音乐本地曲库、AI Agent 会话/Skills/MCP/密钥、浏览器书签/密码/Cookie
- [x] 微信 3.x 与 4.x 目录模式均可正确解析并区分 L1 临时缓存与 L2 聊天媒体/文件缓存
- [x] L2 缓存支持按文件修改/访问时间过滤（仅返回超过 N 天的文件），单元测试全覆盖

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter CacheCleanerTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [ ] Manual check: 本机 Dry-Run 扫描微信/飞书/音乐/AI Agent 软件，核对扫描路径完全避开聊天记录与配置

**Dependencies:** Task 2, Task 11

**Files likely touched:**
- `Packages/LumiCore/Sources/CacheCleaner/CacheRuleModels.swift`
- `Packages/LumiCore/Sources/CacheCleaner/Resources/app_cache_rules.json`
- `Packages/LumiCore/Sources/CacheCleaner/AppCacheScanner.swift`
- `Packages/LumiCore/Tests/CacheCleanerTests/AppCacheScannerTests.swift`

**Estimated scope:** Medium (4 files)

---

### Task 17: 实现应用缓存清理 UI（分级勾选、时间过滤与运行中提示）
**Description:** 构建应用缓存清理界面：按软件分组卡片展示高清图标、L1/L2 占用明细与总可释放空间；为 L2 媒体/音频缓存提供“保留最近 30 / 90 / 180 天”筛选器；清理前检测目标软件（如微信、飞书、音乐 App、浏览器）是否运行，提供“优雅退出并清理”或“跳过”弹窗，并接入 AI 影响说明。

**Acceptance criteria:**
- [x] 默认仅勾选 L1 安全临时缓存，L2 媒体/文件/试听音频缓存默认不勾选且带清晰影响提示
- [x] 切换时间保留过滤器时实时重算可清理大小与文件数
- [x] 清理正在运行的软件缓存前触发检测弹窗，支持优雅退出后自动继续清理

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 在本机实际查看微信/飞书/音乐/AI Agent 缓存分组展示与 L1 试清理，确认聊天记录和登录态完好

**Dependencies:** Task 10, Task 16

**Files likely touched:**
- `Modules/CacheCleaner/CacheCleanerView.swift`
- `Modules/CacheCleaner/CacheCleanerViewModel.swift`
- `Modules/CacheCleaner/RunningAppGuardSheet.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

### Task 18: 实现安装包与压缩包扫描引擎及 UI（`archive-cleaner`）
**Description:** 在 `LumiCore` 的 `ArchiveCleaner` 中扫描默认目录（`~/Downloads`、`~/Desktop`、`~/Documents` 及用户自定义目录）下的 `.dmg`/`.pkg`/`.mpkg`/`.xip` 与 `.zip`/`.tar.gz`/`.rar`/`.7z` 文件，读取创建时间与最近使用时间，智能比对已安装应用列表标记“对应软件已安装”；并在主 App 构建筛选、排序与 AI 辅助界面。

**Acceptance criteria:**
- [x] 准确提取并展示每个文件的大小、创建时间、最近使用时间（支持三者排序与最小体积过滤）
- [x] 对应 `.app` 已安装到 `/Applications` 的安装包自动标注“已安装，可安全清理”并提高推荐值
- [x] 普通 `.zip` 等压缩包默认归为谨慎核对且不自动勾选

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter ArchiveCleanerTests`
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 验证下载目录中的 `.dmg` 与 `.zip` 时间戳、匹配标签与清理功能

**Dependencies:** Task 10, Task 11

**Files likely touched:**
- `Packages/LumiCore/Sources/ArchiveCleaner/ArchiveScanner.swift`
- `Packages/LumiCore/Tests/ArchiveCleanerTests/ArchiveScannerTests.swift`
- `Modules/ArchiveCleaner/ArchiveCleanerView.swift`
- `Modules/ArchiveCleaner/ArchiveCleanerViewModel.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (5 files)

---

### Task 19: 实现 Mach-O 架构解析器、已瘦身去重与安全裁剪引擎（`binary-slimmer`）
**Description:** 在 `LumiCore` 的 `BinarySlimmer` 中实现纯 Swift Mach-O Fat Header 解析器（精确计算可移除架构字节数与节省比例）、实现已瘦身双层防打扰机制（单架构自动过滤 + SQLite `slimming_records` 版本比对）、强制拦截 SIP / Mac App Store / 高风险黑名单，并实现带临时备份的 `lipo -thin` + `codesign` ad-hoc 重签名执行器。

**Acceptance criteria:**
- [x] 纯 Swift Mach-O 解析器对 Universal 与单架构二进制测试夹具解析准确，可节省字节数与比例与 `lipo -detailed_info` 一致
- [x] 单架构或历史版本未变的已瘦身 App 重复扫描时 0 误报、绝不再次出现在待瘦身列表；版本号变更且恢复为 Universal 时重新识别
- [x] 100% 拦截 MAS（`_MASReceipt`）与 SIP 应用；瘦身失败时自动从临时备份完整回滚

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter BinarySlimmerTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [ ] Manual check: 复制一个非 MAS Universal 测试 `.app` 到临时目录执行瘦身，确认瘦身后可正常启动且二次扫描不再提示

**Dependencies:** Task 3, Task 11

**Files likely touched:**
- `Packages/LumiCore/Sources/BinarySlimmer/MachOHeaderParser.swift`
- `Packages/LumiCore/Sources/BinarySlimmer/SlimmingRecordStore.swift`
- `Packages/LumiCore/Sources/BinarySlimmer/BinarySlimmerService.swift`
- `Packages/LumiCore/Sources/BinarySlimmer/Resources/slimmer_exclusions.json`
- `Packages/LumiCore/Tests/BinarySlimmerTests/BinarySlimmerTests.swift`

**Estimated scope:** Medium (5 files)

---

### Task 20: 实现软件瘦身 UI 与已瘦身历史记录视图
**Description:** 构建软件瘦身页面：展示待瘦身应用的当前大小、预计可节省空间、可节省比例（%）、架构标签、AI 兼容性推荐值；首次执行瘦身前展示明确风险说明弹窗；提供“已瘦身历史”折叠/切换视图查看过往瘦身记录与累计节省空间。

**Acceptance criteria:**
- [x] 列表仅显示包含冗余架构且未瘦身的安全候选项，展示精准空间与百分比
- [x] 集成 AI 瘦身推荐值（提示 Rosetta 插件或签名校验风险）与首次瘦身确认弹窗
- [x] 瘦身完成后立即从待瘦身列表移除并归档至“已瘦身历史”视图

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 完整走通扫描 → AI 推荐 → 瘦身 → 历史记录归档 → 再次扫描不重复提示

**Dependencies:** Task 10, Task 19

**Files likely touched:**
- `Modules/BinarySlimmer/BinarySlimmerView.swift`
- `Modules/BinarySlimmer/BinarySlimmerViewModel.swift`
- `Modules/BinarySlimmer/SlimmedHistoryView.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

## Checkpoint 5: 四大专项清理引擎验收
- [x] `OrphanCleanerTests`、`CacheCleanerTests`、`ArchiveCleanerTests`、`BinarySlimmerTests` 全部通过（44/44 total tests passed）
- [x] `xcodebuild` 全量编译通过，四大专项清理 UI 均已接入主导航
- [x] 微信/飞书/音乐/AI Agent 缓存保护红线与已瘦身 0 重复提示单元测试验证通过

---

## Phase 6: 一键清理聚合与发布就绪（`smart-clean` + Release）

### Task 21: 实现一键综合扫描聚合器、安全勾选策略与清理历史统计（`smart-clean`）
**Description:** 在 `LumiCore` 的 `SmartClean` 中实现并发聚合调度器 `SmartCleanCoordinator`，统一编排历史残留、应用缓存（区分 L1/L2）、安装包/压缩包及（可选开关的）软件瘦身；落地安全分级默认勾选策略，并在 `LocalDatabase` 中持久化每次清理战果与累计释放空间。

**Acceptance criteria:**
- [x] 常规环境下并发综合扫描 ≤ 5 秒返回基础聚合结果并支持中途取消
- [x] 默认仅勾选高安全项（孤儿缓存、更新残留、L1 应用缓存、已安装 App 的 `.dmg`/`.pkg`），L2 缓存、普通 `.zip` 与软件瘦身默认不勾选
- [x] 清理完成后准确汇总各维度实际释放字节数并写入清理历史表

**Verification:**
- [x] Tests pass: `swift test --package-path Packages/LumiCore --filter SmartCleanTests`
- [x] Build succeeds: `swift build --package-path Packages/LumiCore`
- [x] Manual check: 验证取消扫描与部分项失败时的回滚/汇总逻辑

**Dependencies:** Task 14, Task 16, Task 18, Task 19

**Files likely touched:**
- `Packages/LumiCore/Sources/SmartClean/SmartCleanModels.swift`
- `Packages/LumiCore/Sources/SmartClean/SmartCleanCoordinator.swift`
- `Packages/LumiCore/Sources/SmartClean/CleanHistoryStore.swift`
- `Packages/LumiCore/Tests/SmartCleanTests/SmartCleanTests.swift`

**Estimated scope:** Medium (4 files)

---

### Task 22: 实现首页一键清理仪表盘与可视化空间释放成果报告 UI
**Description:** 构建 App 默认首页“一键清理”视图：展示磁盘总览与“累计已释放空间”徽章、一键扫描动画、分类折叠结果列表（可展开微调勾选项并触发 AI 批量分析）、清理实时进度，以及清理完成后的可视化成果报告卡片（本次释放总量、各分类贡献条形图、失败项重试入口）。

**Acceptance criteria:**
- [x] 扫描、勾选确认、执行清理、成果报告形成完整丝滑闭环
- [x] 清理完成页面清晰展示本次释放总空间（MB/GB）、文件数、分类贡献占比与失败项原因
- [x] 首页持久化显示历史累计释放空间

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 执行端到端一键扫描与安全项清理，核对成果报告数值与实际磁盘释放一致

**Dependencies:** Task 10, Task 21

**Files likely touched:**
- `Modules/SmartClean/SmartCleanHomeView.swift`
- `Modules/SmartClean/SmartCleanViewModel.swift`
- `Modules/SmartClean/CleanReportCardView.swift`
- `App/MainWindowView.swift`

**Estimated scope:** Medium (4 files)

---

### Task 23: 配置 Developer ID 签名、Apple 公证打包脚本与开源文档
**Description:** 编写自动化构建、Developer ID 代码签名、`notarytool` Apple 公证及 DMG 制作脚本（`scripts/release.sh`），并完善开源项目文档 `README.md`（功能介绍、权限说明、安全红线、中转站 AI 配置指南、缓存规则 JSON 贡献方式）。

**Acceptance criteria:**
- [x] `scripts/release.sh` 支持 Release 构建、签名、公证、装订票据（`stapler`）并输出可分发 DMG
- [ ] 导出包在开启 Gatekeeper 的 macOS 环境通过 `spctl --assess --type execute` 校验（需填入开发者证书与公证凭据后执行）
- [x] `README.md` 内容清晰完整，符合 MIT 开源发布标准

**Verification:**
- [x] Build succeeds: `xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build`
- [ ] Manual check: 填入 `DEVELOPER_ID_APP` 与 `NOTARY_PROFILE` 后运行 `./scripts/release.sh` 并检查 `spctl` 校验结果

**Dependencies:** Task 22

**Files likely touched:**
- `scripts/release.sh`
- `README.md`
- `CONTRIBUTING.md`

**Estimated scope:** Small (3 files)

---

## Checkpoint 6 (Final): 发布前全量验收
- [x] `swift test --package-path Packages/LumiCore` 全量测试 100% 通过（46/46 passed）
- [x] `xcodebuild` 全量构建通过（App + 嵌入式 `LumiCleanerHelper` + `LaunchDaemons` plist），发布公证脚本已就绪
- [x] 全部 10 个能力模块与 8 大功能页面均已完整实现并接入主导航
- [ ] 待你填入 Apple Developer Team 签名运行并做最终人工体验验收后发布 v1.0.0
