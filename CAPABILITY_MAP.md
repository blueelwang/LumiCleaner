# Capability Map: LumiCleaner

| Module id | Responsibility | Depends on |
|---|---|---|
| `core-foundation` | 文件系统高速并发扫描、路径安全白名单、空间统计、删除/移入废纸篓执行器、SMAppService Helper XPC 协议 | — |
| `permission-guide` | 权限状态实时检测（FDA / Helper）、小白向导式引导 UI、一键跳转系统设置 | `core-foundation` |
| `ai-advisor` | BYOK 模型配置管理（Keychain 存储、中转站兼容）、元数据脱敏、批量/单项 Prompt 编排、推荐值与用途描述、本地缓存 | `core-foundation` |
| `app-uninstaller` | 全来源 App 索引（Homebrew / MAS / 手动）、最近使用时间与总大小统计、排序搜索、关联文件查找与彻底卸载 | `core-foundation`, `ai-advisor` |
| `orphan-cleaner` | 历史卸载残留（孤儿文件）与软件自动更新包/历史版本缓存扫描与清理 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `cache-cleaner` | 不卸载前提下的应用缓存专项清理（微信、飞书、钉钉、浏览器、开发工具及通用 App 缓存），含 L1/L2 安全分级与按时间保留过滤 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `archive-cleaner` | 安装包（`.dmg`/`.pkg`）与压缩包（`.zip`/`.tar.gz` 等）扫描、创建/最近使用时间分析、关联已装软件识别 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `binary-slimmer` | Mach-O 架构解析、已瘦身智能过滤、非本机架构安全裁剪（`lipo` + 重签名）、节省比例估算与风险拦截 | `core-foundation`, `app-uninstaller`, `ai-advisor` |
| `memory-optimizer` | 实时内存与内存压力监控、高占用进程展示、非活跃内存释放（`purge`）、可选菜单栏小组件 | `core-foundation` |
| `smart-clean` | 一键综合扫描聚合引擎、按安全级别自动勾选策略、批量清理执行与空间释放成果报告 | `orphan-cleaner`, `cache-cleaner`, `archive-cleaner`, `binary-slimmer`, `ai-advisor` |

## Build Order

```text
Stage 1: core-foundation
Stage 2: permission-guide, ai-advisor, memory-optimizer (parallel)
Stage 3: app-uninstaller
Stage 4: orphan-cleaner, cache-cleaner, archive-cleaner, binary-slimmer (parallel)
Stage 5: smart-clean
```
