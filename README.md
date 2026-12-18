<div align="center">
  <img src="Resources/AppIcon-1024.png" width="112" height="112" alt="LumiCleaner Icon" />
  <h1>LumiCleaner</h1>
  <p><strong>原生 Swift + SwiftUI 开发的开源 macOS 智能清理与优化工具</strong></p>
  <p>安全彻底清理应用残留、专项缓存、安装包与多余 CPU 架构，内置实时内存监控与可选 BYOK AI 智能助手</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0" />
    <img src="https://img.shields.io/badge/UI-SwiftUI-0D96F6" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-555555" alt="Apple Silicon & Intel" />
    <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License" />
  </p>
</div>

---

## 为什么选择 LumiCleaner？

在日常使用 macOS 时，我们经常遇到以下痛点，而 LumiCleaner 正是为此从零独立设计：

| 常见痛点 | LumiCleaner 的解决方案 |
| :--- | :--- |
| **微信 / 飞书 / AI 工具 / 音乐软件越用越大，又不敢乱删** | **专项应用缓存清理**：内置常见国产与开发工具规则，区分 **L1 安全缓存** 与 **L2 媒体附件**，支持按 **30 / 90 / 180 天**保留过滤，硬编码保护聊天记录数据库、登录态、本地曲库及 AI Skills / MCP / 密钥。 |
| **老牌卸载工具经常「删不掉」，`~/Library` 留下一堆垃圾** | **官方 `SMAppService` 特权助手 + 历史孤儿扫描**：授权一次长期免打扰，可提权清理 `/Library` 系统级残留、停止后台守护进程，并主动揪出已卸载软件遗留的孤儿目录与自动更新残包。 |
| **Homebrew、App Store、手动安装混杂，卸载不彻底** | **全来源应用管理**：自动识别三类来源，展示 Spotlight 最近使用时间与关联文件大小，卸载 Homebrew 应用时自动联动 `brew uninstall --cask`。 |
| **Apple Silicon 上大量 Universal 应用携带无用 `x86_64` 体积** | **Mach-O 架构瘦身**：纯 Swift 解析通用二进制切片，精准计算可省空间；带临时备份回滚与 ad-hoc 重签名，自动屏蔽系统 SIP / App Store 应用，且已瘦身版本 0 重复提示。 |
| **面对陌生残留目录不敢下手，又不想为清理软件按年订阅** | **100% 本地开源 + 可选 BYOK AI 助手**：支持接入 OpenAI、DeepSeek、各类兼容中转站或本地 Ollama，仅发送脱敏元数据即可解释目录用途并给出清理推荐分；不配置 AI 也能使用全部核心功能。 |

---

## 核心功能与界面预览

> 以下截图均采用脱敏演示数据渲染，展示 LumiCleaner 真实原生界面。

### 1. 一键智能清理
并发聚合 **L1 安全应用缓存**、**历史卸载残留与更新包**、**已安装软件对应的 `.dmg`/`.pkg` 安装包**，默认仅勾选高安全项（L2 媒体与普通压缩包默认不勾选），清理后生成可视化空间释放报告并累计统计历史释放空间。

![一键智能清理](docs/screenshots/smart-clean.png)

---

### 2. 全来源应用彻底卸载
自动识别 **Homebrew Cask**、**Mac App Store** 与 **手动安装**三类应用，支持按占用空间、最久未使用时间排序和关键词搜索；选中应用即可在右侧抽屉查看所有关联目录、勾选保留项、自动停止后台进程并联动执行 `brew uninstall --cask`。

![全来源应用清理](docs/screenshots/app-uninstaller.png)

---

### 3. 应用缓存专项清理（不卸载软件）
针对高频“吃空间”软件提供精细化清理规则，无需卸载应用即可释放数 GB 至数十 GB 空间：
- **通讯与办公**：微信 3.x / 4.x、飞书、企业微信、钉钉、QQ、Slack、Telegram
- **AI Agent 与编程**：Cursor、Claude、ChatGPT、Cherry Studio、Windsurf、Claude Code、Codex
- **音乐软件**：网易云音乐、QQ 音乐、Spotify、Apple Music、汽水音乐
- **浏览器与开发工具**：Chrome、Arc、Edge、Brave、Xcode / JetBrains / Homebrew 缓存等

支持 **L1 安全 / L2 媒体分级** 与 **L2 保留近 30 / 90 / 180 天**时间过滤，严守聊天记录数据库、登录态与开发配置保护红线。

![应用缓存专项清理](docs/screenshots/cache-cleaner.png)

---

### 4. 软件架构瘦身（Mach-O Binary Slimmer）
在 Apple Silicon（或 Intel）Mac 上，许多通用二进制（Universal Binary）应用同时打包了 `arm64` 与 `x86_64` 两套代码。LumiCleaner 可精准解析 Mach-O 切片并安全裁剪非本机架构：
- 自动拦截 **Mac App Store** 与 **系统 SIP 保护应用**
- 裁剪前自动临时备份，失败自动回滚，完成后自动 ad-hoc 重签名
- SQLite 记录已瘦身应用版本号，同版本 **0 重复提示**

![软件架构瘦身](docs/screenshots/binary-slimmer.png)

---

### 5. 实时内存监控与优化
基于 macOS Mach VM API 实时监测物理内存构成（活跃 / 核心联动 / 压缩 / 非活跃 / 交换区）与系统内存压力等级，列出 Top 10 高内存占用应用，支持一键温和退出以及通过特权助手按需释放非活跃内存（`purge`），并支持可选**菜单栏常驻监控**。

![实时内存监控与优化](docs/screenshots/memory-optimizer.png)

---

### 6. 更多实用能力
- **历史残留与更新包清理**：专项扫描已卸载软件遗留的 `~/Library` 与 `/Library` 孤儿目录、Sparkle / ShipIt 自动更新残包、JetBrains 旧版本目录（自动保留最新版）及 Homebrew 旧下载缓存。
- **安装包与压缩包清理**：扫描 `.dmg` / `.pkg` / `.zip` / `.tar.gz` 等文件，展示创建时间与最近使用时间，并智能标记对应应用已安装的安装包。
- **BYOK AI 智能助手（完全可选）**：支持 OpenAI、DeepSeek、OpenAI 兼容中转站（自定义 Base URL）及本地 Ollama；API Key 仅加密存储于 macOS Keychain，支持按需“一键批量分析”与单项“问 AI”，带 30 天本地 SQLite 缓存与离线规则降级。
- **3 步式小白权限引导**：引导完成完整磁盘访问权限（支持将应用图标直接拖入系统设置列表）与 `SMAppService` 特权助手授权，随时可在左下角「权限状态中心」查看和补全状态。

---

## 安全与隐私原则

1. **默认可逆**：普通清理默认移入系统废纸篓（Move to Trash），避免误删无法找回。
2. **双重路径安全校验**：主 App 与特权 Helper 均强制执行 `PathSafetyValidator`（规范化路径 + 符号链接逃逸检测 + 系统目录与敏感数据红线拦截）。
3. **签名校验 XPC 通信**：特权助手严格校验调用方代码签名（Bundle ID + Team ID），仅开放固定原子操作，绝不暴露任意 Shell 执行接口。
4. **隐私最小化、零遥测**：所有扫描均在本地完成；使用 AI 功能时仅发送脱敏后的路径与元信息（自动将系统用户名替换为 `~`），绝不读取或上传任何文件内容。

---

## 系统要求

- **操作系统**：macOS 14.0 (Sonoma) 及以上（原生支持 Apple Silicon 与 Intel）
- **开发环境**（仅自行源码编译需要）：Xcode 16+ / Swift 6.0+

---

## 本地构建与测试

```bash
# 1. 克隆仓库
git clone git@github.com:blueelwang/LumiCleaner.git
cd LumiCleaner

# 2. 运行核心引擎全部单元测试（LumiCore 零第三方依赖）
swift test --package-path Packages/LumiCore

# 3. 编译 macOS App 与嵌入式 SMAppService 特权助手
xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build

# 4. 使用 Apple Developer ID 签名、公证并打包发布 DMG（可选）
DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)" \
DEVELOPMENT_TEAM="TEAMID" \
NOTARY_PROFILE="lumicleaner-notary" \
./scripts/release.sh
```

---

## 项目结构

```text
LumiCleaner/
├── App/                     # 应用入口、主窗口、侧边栏导航与菜单栏常驻控制
├── Core/                    # 客户端 XPC 封装（PrivilegedHelperClient）
├── Helper/                  # SMAppService 特权助手守护进程与签名校验
├── Modules/                 # 各功能模块 SwiftUI 视图与 ViewModel
│   ├── SmartClean/          # 一键智能清理与释放报告
│   ├── AppUninstaller/      # 全来源应用卸载与详情抽屉
│   ├── OrphanCleaner/       # 历史残留与自动更新包清理
│   ├── CacheCleaner/        # 应用缓存专项清理
│   ├── ArchiveCleaner/      # 安装包与压缩包清理
│   ├── BinarySlimmer/       # Mach-O 架构瘦身
│   ├── MemoryOptimizer/     # 实时内存监控与优化
│   ├── AIAdvisor/           # BYOK AI 设置与评分/解释组件
│   └── PermissionGuide/     # 3 步式引导与权限状态中心
├── Packages/LumiCore/       # 零第三方依赖的纯 Swift 核心引擎与完整单元测试
├── docs/                    # PRD 与脱敏界面截图
└── scripts/release.sh       # 签名、公证与 DMG 打包脚本
```

---

## 参与贡献与开源协议

欢迎提交 Issue、Feature Request 或 Pull Request，详情请参考 [CONTRIBUTING.md](CONTRIBUTING.md)。

本项目基于 [MIT License](LICENSE) 开源。
