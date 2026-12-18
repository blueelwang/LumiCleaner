# LumiCleaner

一款使用原生 **Swift + SwiftUI** 开发的开源 macOS 智能清理与优化工具（MIT 协议，全新独立实现）。

## 核心功能

- **一键智能清理**：并发聚合历史残留、自动更新包、L1 安全应用缓存与已安装对应的安装包，默认仅勾选高安全项，并输出可视化空间释放报告与累计释放统计。
- **全来源应用清理**：自动识别 **Homebrew Cask / Mac App Store / 手动安装**三类应用，展示最近使用时间（Spotlight）与占用空间，支持搜索、排序、关联残留勾选、停止后台守护进程并联动 `brew uninstall --cask`。
- **历史卸载残留与更新包清理**：扫描已卸载软件遗留的 `~/Library` 与 `/Library` 孤儿目录，以及 Sparkle/ShipIt 自动更新残留、JetBrains 旧版本目录（保留最新版）与 Homebrew 旧下载缓存。
- **应用缓存专项清理（不卸载软件）**：内置 **微信 3.x/4.x、飞书、企业微信、钉钉、QQ、Slack、Telegram、音乐软件（网易云/QQ 音乐/Spotify/Apple Music/汽水音乐）、AI Agent 软件（Cursor/Claude/ChatGPT/Cherry Studio/Windsurf/Claude Code/Codex）、主流浏览器与开发工具** 规则，支持 **L1/L2 安全分级** 与 **L2 保留近 30/90/180 天过滤**，严守聊天记录数据库、登录态、本地曲库与 AI Skills/MCP/密钥保护红线。
- **安装包与压缩包清理**：扫描 `.dmg`/`.pkg`/`.zip`/`.tar.gz` 等，展示创建时间与最近使用时间，智能识别对应软件已安装的安装包。
- **软件瘦身（Mach-O 架构裁剪）**：纯 Swift 解析 Universal Binary 架构切片，精准计算可节省空间与比例；单架构及 SQLite 同版本已瘦身应用 0 重复提示；强拦截 Mac App Store 与系统 SIP 应用，带临时备份回滚与 ad-hoc 重签名。
- **BYOK AI 智能助手**：支持用户自行配置 **OpenAI 官方、DeepSeek、各类 OpenAI 兼容中转站（自定义 Base URL）及本地 Ollama**，API Key 仅加密存于 macOS Keychain；严格脱敏元数据（替换系统用户名为 `~`，绝不读取或上传文件内容），支持按需“一键批量分析”与单项“问 AI”解释软件/插件/残留用途及清理推荐分，带 30 天本地 SQLite 缓存与离线规则降级。
- **小白权限向导与 `SMAppService` 特权助手**：3 步式引导完成完整磁盘访问权限（FDA）与特权助手授权，解决老牌卸载工具在系统目录经常“删不掉”的问题。
- **实时内存监控与优化**：基于 Mach VM API 实时监测内存构成、压力等级与 Top 10 高占用应用，支持一键温和退出及通过特权助手释放非活跃内存（`purge`），支持可选菜单栏常驻模式。

## 系统要求

- macOS 14.0 (Sonoma) 及以上（支持 Apple Silicon 与 Intel）
- Xcode 16+ / Swift 6.0+（仅开发构建需要）

## 本地开发与测试

```bash
# 1. 运行核心引擎全部单元测试（零第三方依赖）
swift test --package-path Packages/LumiCore

# 2. 构建 macOS App 与嵌入式 SMAppService 特权助手
xcodebuild -project LumiCleaner.xcodeproj -scheme LumiCleaner -configuration Debug build

# 3. 使用 Apple Developer ID 签名并公证发布 DMG
DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)" \
DEVELOPMENT_TEAM="TEAMID" \
NOTARY_PROFILE="lumicleaner-notary" \
./scripts/release.sh
```

## 安全与隐私原则

1. **默认可逆**：普通清理默认移入废纸篓，而非直接不可逆删除。
2. **双重路径防护**：主 App 与特权 Helper 均强制执行 `PathSafetyValidator`（规范化路径 + 符号链接逃逸检测 + 系统/敏感数据红线拦截）。
3. **签名校验 XPC**：Helper 校验调用方代码签名（Bundle ID + Team ID），仅开放固定原子操作，绝不暴露任意 Shell 执行接口。
4. **隐私最小化**：AI 分析仅发送脱敏元数据，离线或未配置 Key 时 100% 功能可用。

## License

[MIT License](./LICENSE)
