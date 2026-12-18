# Implementation Plan: LumiCleaner

> **对应需求文档**：[docs/PRD.md](../docs/PRD.md)（Approved v1.2）  
> **能力模块索引**：[CAPABILITY_MAP.md](../CAPABILITY_MAP.md)  
> **开发环境**：macOS 15.7.2 (arm64) · Xcode 26.1.1 · Swift 6.2.1 · Target macOS 14.0+

---

## 1. Overview

`LumiCleaner` 是一款面向 macOS 14+ 的原生 Swift / SwiftUI 开源智能清理工具，采用 **“本地模块化 Swift Package 引擎（`Packages/LumiCore`）+ 原生 macOS Xcode 宿主应用与特权助手（`LumiCleaner.xcodeproj`）”** 的双层架构。所有核心扫描、白名单校验、Mach-O 解析、缓存规则、脱敏与 AI 编排逻辑均位于 `LumiCore` 中，可通过 `swift test` 快速独立测试；UI 与 `SMAppService` 特权助手位于 Xcode 工程中，以垂直切片方式分 6 个阶段逐步交付、每 2–3 个任务设置验证检查点。

---

## 2. Architecture Decisions

### 2.1 双层工程结构（SwiftPM 引擎 + Xcode App/Helper）
- **决策**：将 9 个业务引擎模块放进本地 Swift Package `Packages/LumiCore`，每个模块对应一个独立 Target（其中 `core-foundation` 的 Swift Target 命名为 `LumiCoreFoundation`，避免与系统框架 `CoreFoundation` 冲突）；Xcode 工程包含 `LumiCleaner`（Bundle ID: `com.lumicleaner.app`）和 `LumiCleanerHelper`（Bundle ID: `com.lumicleaner.app.helper`）两个 Target，引用 `LumiCore`。
- **原因**：
  1. SwiftPM 编译期强制执行 `CAPABILITY_MAP.md` 中的单向依赖，彻底杜绝模块间循环依赖；
  2. 命令行 `swift test --package-path Packages/LumiCore` 即可秒级运行全部核心引擎单元测试，不依赖 GUI 环境；
  3. Xcode 工程负责 `SMAppService` 嵌入、Entitlements、Developer ID 签名与 Apple 公证，职责清晰。

### 2.2 提权与安全通信设计（`SMAppService` + XPC 签名校验）
- **决策**：使用 macOS 13+ 原生 `SMAppService.daemon` 注册 `LumiCleanerHelper`，主 App 通过 `NSXPCConnection` 调用受控原子接口（`removeItem(atPath:)`、`unloadLaunchJob(label:plistPath:)`、`purgeMemory()`）。
- **安全护栏**：
  - Helper 端在 `listener(_:shouldAcceptNewConnection:)` 中通过 `SecCodeCopyGuestWithAttributes` + `SecCodeCheckValidity` 校验调用方必须与自身拥有相同 Team ID 与合法 Bundle ID；
  - Helper 端再次执行 `PathSafetyValidator` 规范化与系统白名单校验（防御符号链接穿越与越权路径），绝不暴露任意 Shell 执行接口；
  - 开发调试阶段（未配置签名证书时）提供协议抽象层，单元测试走 Mock 执行器。

### 2.3 规则驱动的缓存与更新包清理（JSON Rules + 绝对保护红线）
- **决策**：微信（兼容 3.x 与 4.x）、飞书、企微/钉钉/QQ、音乐软件（网易云/QQ音乐/Spotify/Apple Music/汽水音乐）、AI Agent 软件（Cursor/Claude/ChatGPT/Cherry Studio/Windsurf/Antigravity/Claude Code/Codex/Ollama）、浏览器及开发工具的清理规则统一用声明式 JSON 定义，内嵌于 `Resources/Rules/`。
- **安全机制**：每条规则明确声明 `safetyLevel`（`L1` 可重建安全缓存 vs `L2` 媒体/离线附件/音频试听缓存）、`protectedPatterns`（红线目录与文件名模式，如微信 `Message/*.db`、飞书登录态、AI Agent 会话/Skills/MCP/凭据、音乐本地曲库）及 `supportsAgeFilter`（支持 30/90/180 天过滤）。

### 2.4 Mach-O 二进制解析与“已瘦身不重复提示”
- **决策**：纯 Swift 直接解析 Mach-O Header（`FAT_MAGIC` / `FAT_CIGAM` / `FAT_MAGIC_64`）获取所有架构切片及精确字节数（避免为几百个 App 频繁 fork `lipo -info` 进程导致扫描卡顿），仅在实际执行瘦身时调用 `/usr/bin/lipo -thin` 与 `/usr/bin/codesign --force --deep --sign -`。
- **防重复提示**：实时结构判定（已是单架构直接过滤） + SQLite `slimming_records` 表按 `(bundle_id, short_version, build_version)` 记录已瘦身历史，版本未升级前永不重复提示。

### 2.5 AI BYOK 架构（原生 `URLSession` + Keychain + SQLite 缓存）
- **决策**：零第三方网络依赖，直接使用 `URLSession` 对接 OpenAI 兼容 `/chat/completions` 与 `/models` 接口（天然兼容官方、One-API/New-API 中转站与本地 Ollama）；API Key 存于 macOS Keychain；结果按 `(feature_hash, rule_version)` 缓存于本地 SQLite（30 天 TTL）；请求前强制经由 `MetadataSanitizer` 替换 `/Users/<username>` 为 `~` 并拦截任何文件内容字段。

---

## 3. Dependency Graph

```text
Packages/LumiCore:
  CoreFoundation (扫描 / 白名单 / 删除器 / XPC 协议 / SQLite 封装)
      ├── AIAdvisor (Keychain / 脱敏 / OpenAI 兼容客户端 / 缓存 / 规则降级)
      ├── MemoryOptimizer (Mach VM 统计 / Top 进程 / purge 调用)
      └── AppUninstaller (多来源索引 / Spotlight 最近使用时间 / 关联文件 / 卸载)
              ├── OrphanCleaner (孤儿残留 / 更新包与历史版本规则)
              ├── CacheCleaner (微信/飞书/音乐/AI Agent/浏览器/通用缓存)
              ├── ArchiveCleaner (安装包/压缩包 / 创建与最近使用时间 / 已装比对)
              └── BinarySlimmer (Mach-O 解析 / 已瘦身去重 / lipo + codesign)
                      └── SmartClean (一键聚合 / 安全分级勾选 / 成果报告)

Xcode App & Helper:
  LumiCleanerHelper (SMAppService Daemon, 依赖 CoreFoundation)
  LumiCleaner.app (SwiftUI 主界面 + PermissionGuide + 菜单栏, 依赖全部 LumiCore 模块)
```

---

## 4. Build & Test Commands

```bash
# 1. 运行核心引擎全部单元测试（毫秒～秒级反馈）
swift test --package-path /Users/wym/dev/creative/LumiCleaner/Packages/LumiCore

# 2. 运行单个模块测试（示例：CoreFoundation）
swift test --package-path /Users/wym/dev/creative/LumiCleaner/Packages/LumiCore --filter CoreFoundationTests

# 3. 构建 macOS App 与 Helper（Xcode 命令行）
xcodebuild -project /Users/wym/dev/creative/LumiCleaner/LumiCleaner.xcodeproj \
  -scheme LumiCleaner -configuration Debug build

# 4. 运行 Xcode 集成测试
xcodebuild -project /Users/wym/dev/creative/LumiCleaner/LumiCleaner.xcodeproj \
  -scheme LumiCleaner test
```

---

## 5. Task List Index

完整任务规格（验收标准、验证命令、依赖关系、涉及文件、规模估算）见 [tasks/todo.md](./todo.md)。

### Phase 1: 工程底座与安全核心（`core-foundation`）
- Task 1: 初始化 Git 仓库与 `Packages/LumiCore` 模块骨架
- Task 2: 实现路径安全白名单校验器与高速并发目录扫描器
- Task 3: 实现安全删除器、XPC 提权协议与 SQLite 存储底座
- **Checkpoint 1**: Foundation 底座测试与安全红线验证

### Phase 2: 原生桌面骨架、权限向导与内存优化（`permission-guide` + `memory-optimizer`）
- Task 4: 搭建 `LumiCleaner.xcodeproj` 原生 SwiftUI 宿主工程与主导航框架
- Task 5: 实现权限状态检测与小白向导式配置引导（FDA / Helper / AI）
- Task 6: 实现 `LumiCleanerHelper`（`SMAppService` Daemon + XPC 签名校验 + 原子操作）
- Task 7: 实现实时内存与压力监控引擎、仪表盘 UI 及可选菜单栏模式
- **Checkpoint 2**: App 启动、权限引导、Helper 通信与内存优化端到端验证

### Phase 3: AI 能力底座（`ai-advisor`）
- Task 8: 实现 BYOK 模型配置管理、Keychain 存储与连接测试
- Task 9: 实现元数据脱敏器、SQLite 缓存与批量/单项结构化分析引擎
- Task 10: 实现 AI 设置页与通用“问 AI / 批量分析”可复用 UI 组件
- **Checkpoint 3**: AI 脱敏审计、缓存命中与中转站/Ollama 连通验证

### Phase 4: 应用清理核心（`app-uninstaller`）
- Task 11: 实现全来源应用索引引擎（Homebrew / MAS / 手动、最近使用时间、体积）
- Task 12: 实现关联残留扫描器与彻底卸载执行器（进程终止、`launchctl`、Homebrew 联动）
- Task 13: 实现应用清理主视图与卸载详情抽屉 UI
- **Checkpoint 4**: 应用列表性能与彻底卸载流程验证

### Phase 5: 四大专项清理引擎（可并行切片）
- Task 14: 实现历史卸载残留与自动更新包扫描引擎（`orphan-cleaner`）
- Task 15: 实现历史卸载残留清理 UI
- Task 16: 实现应用缓存专项规则库与扫描引擎（`cache-cleaner`：微信/飞书/音乐/AI Agent/浏览器/开发工具/通用缓存）
- Task 17: 实现应用缓存清理 UI（L1/L2 分级、按天数保留过滤、运行中退出提示）
- Task 18: 实现安装包与压缩包扫描引擎及 UI（`archive-cleaner`）
- Task 19: 实现 Mach-O 架构解析器、已瘦身去重与安全裁剪引擎（`binary-slimmer`）
- Task 20: 实现软件瘦身 UI 与已瘦身历史记录视图
- **Checkpoint 5**: 四大专项清理与红线防误删全面验证

### Phase 6: 一键清理与公证分发（`smart-clean` + Release）
- Task 21: 实现一键综合扫描聚合器、安全勾选策略与清理历史统计
- Task 22: 实现首页一键清理仪表盘与可视化成果报告 UI
- Task 23: 配置 Developer ID 签名、Apple Notarization 打包脚本与开源文档
- **Checkpoint 6 (Final)**: 全量回归、性能达标与干净环境安装验收

---

## 6. Risks and Mitigations

| Risk | Impact | Mitigation |
| :--- | :--- | :--- |
| 微信 3.x / 4.x 或飞书更新导致缓存子目录路径变动 | High | 采用多路径模式匹配 + 独立 JSON 规则文件，且硬编码 `Message/*.db`、凭据目录为绝对排除黑名单，扫不到宁可跳过绝不猜路径删除 |
| `lipo` 瘦身 + ad-hoc 重签导致部分强校验 App 无法启动 | High | 强制禁止 MAS/SIP 应用；内置高风险黑名单；瘦身前备份原 Mach-O 并在重签校验通过后删除备份；默认不纳入一键清理勾选 |
| `SMAppService` Helper 提权接口被恶意第三方进程滥用 | High | Helper XPC 监听器严格校验调用方签名（Team ID + Bundle ID），仅开放固定原子指令并在 Helper 侧复查 `PathSafetyValidator` |
| 部分用户关闭 Spotlight 索引导致 `kMDItemLastUsedDate` 为空 | Med | 读取失败时优雅降级显示“未使用/未知”，排序时归入独立分组，不产生错误时间戳 |
| 中转站大模型返回非标准 JSON 或限流超时 | Med | 强制 JSON Schema 约束 + 容错提取器（剥离 Markdown 代码块）+ 超时重试与无感降级到本地规则引擎 |
| 全盘扫描 `~/Library` 引发 UI 卡顿或内存峰值过高 | Med | 全部扫描运行在后台 `TaskGroup` 并控制最大并发度，使用流式更新（`AsyncStream`）分批刷新 UI |

---

## 7. Parallelization Opportunities

- **可并行**：
  - Phase 2 中 Task 5（权限引导）与 Task 7（内存监控）彼此独立，可并行；
  - Phase 5 中四个专项清理模块（Task 14-15 孤儿残留、Task 16-17 应用缓存、Task 18 安装包压缩包、Task 19-20 软件瘦身）共享稳定的 `CoreFoundation` 与 `AppUninstaller` 契约，完全支持并行开发。
- **必须串行**：
  - Phase 1（`CoreFoundation`）必须最先落地并锁定公共数据模型与协议；
  - Phase 4（`AppUninstaller`）须先于 Phase 5 完成（因为孤儿残留、缓存关联、安装包关联、软件瘦身均依赖已安装应用索引）；
  - Phase 6（`SmartClean`）须在 Phase 5 完成后汇总聚合。

---

## 8. Confirmed Decisions

1. **Bundle Identifier**：主 App 为 `com.lumicleaner.app`，特权助手为 `com.lumicleaner.app.helper`。
2. **SQLite 存储方案**：采用 macOS 系统自带 `libsqlite3` 轻量封装（零第三方依赖）。
