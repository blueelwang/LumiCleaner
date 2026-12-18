# Contributing to LumiCleaner

欢迎通过 PR 为 LumiCleaner 补充应用缓存规则、更新包规则或功能改进！

## 开发规范

1. **纯净开源（Clean Room）**：严禁复制粘贴任何非 MIT/BSD/Apache 自由协议项目（例如带 Commons Clause 的项目）的源码。
2. **TDD 与单测要求**：修改 `Packages/LumiCore` 中的任意扫描、匹配、白名单、Mach-O 解析或脱敏逻辑，都必须附带对应单元测试并通过：
   ```bash
   swift test --package-path Packages/LumiCore
   ```
3. **新增应用缓存规则审核红线**：
   - 在 `Packages/LumiCore/Sources/CacheCleaner/CacheRuleModels.swift` 新增规则时，必须明确区分 `safetyLevel`（`.safeL1` 可重建安全缓存 vs `.reviewL2` 媒体/离线附件/试听音频缓存）；
   - 必须显式填写 `protectedSubstrings`，将聊天记录数据库、账号登录态、Cookie、本地下载曲库、AI 会话记录/Skills/MCP/密钥目录列为绝对保护红线；
   - 必须为新规则编写红线保护单元测试。
