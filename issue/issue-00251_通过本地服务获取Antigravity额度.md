---
uid: "00251"
title: 通过本地服务获取Antigravity额度
id: 0.2.0-DATA-B-016
type: DATA
status: 进行中（原文同时包含已完成与未完成项）。
版本管理: Git。
来源: '`REQUIREMENTS.md` @ `211555173930360a07f45b8f9662463ed7519dba`；标题路径：任务清单 / Phase - v0.2.0 - Quota Bar 核心功能 / sub/main: 获取真实订阅与额度数据。'
原稳定 ID: '`0.2.0-DATA-B-000`, `0.2.0-DATA-B-001`, `0.2.0-DATA-B-002`, `0.2.0-DATA-B-003`, `0.2.0-DATA-B-004`, `0.2.0-DATA-B-005`, `0.2.0-DATA-B-009`, `0.2.0-DATA-B-010`, `0.2.0-DATA-B-011`, `0.2.0-DATA-B-012`, `0.2.0-DATA-B-013`, `0.2.0-DATA-B-006`, `0.2.0-DATA-B-007`, `0.2.0-DATA-B-008`, `0.2.0-DATA-B-014`, `0.2.0-DATA-B-015`, `0.2.0-DATA-B-016`, `0.2.0-DATA-B-017`, `0.2.0-DATA-B-018`, `0.2.0-DATA-B-019`, `0.2.0-DATA-B-020`, `0.2.0-DATA-B-021`, `0.2.0-DATA-B-028`；不改写或重编号这些既有 ID。'
拆分前ID: '`0.2.0-DATA-B-000`（沿用旧ID，不新增编号）。'
本任务原稳定ID: '`0.2.0-DATA-B-016`。'
状态范围: 上方状态保留迁移前汇总；本任务逐项勾选、撤销标记和阻塞说明以本文件原文为准，未重新验收。
迁移前文件: '`issue/issue-0.2.0-DATA-B-000-DATA-subscription-quota-data-versioncontrolid.md`（历史来源路径；原始来源版本见既有来源property）。'
迁移前标题: 'sub/main: 获取真实订阅与额度数据。'
同源任务: '[建立真实订阅额度的多来源获取与失败降级](issue-00091_%E5%BB%BA%E7%AB%8B%E7%9C%9F%E5%AE%9E%E8%AE%A2%E9%98%85%E9%A2%9D%E5%BA%A6%E7%9A%84%E5%A4%9A%E6%9D%A5%E6%BA%90%E8%8E%B7%E5%8F%96%E4%B8%8E%E5%A4%B1%E8%B4%A5%E9%99%8D%E7%BA%A7.md)、[仅按真实订阅档位映射价格](issue-00018_%E4%BB%85%E6%8C%89%E7%9C%9F%E5%AE%9E%E8%AE%A2%E9%98%85%E6%A1%A3%E4%BD%8D%E6%98%A0%E5%B0%84%E4%BB%B7%E6%A0%BC.md)、[按系统地区换算订阅价格币种](issue-00122_%E6%8C%89%E7%B3%BB%E7%BB%9F%E5%9C%B0%E5%8C%BA%E6%8D%A2%E7%AE%97%E8%AE%A2%E9%98%85%E4%BB%B7%E6%A0%BC%E5%B8%81%E7%A7%8D.md)、[通过OAuth与Web接口获取Kimi额度](issue-00242_%E9%80%9A%E8%BF%87OAuth%E4%B8%8EWeb%E6%8E%A5%E5%8F%A3%E8%8E%B7%E5%8F%96Kimi%E9%A2%9D%E5%BA%A6.md)、[展示已安装但尚未接入Dashboard的应用](issue-00082_%E5%B1%95%E7%A4%BA%E5%B7%B2%E5%AE%89%E8%A3%85%E4%BD%86%E5%B0%9A%E6%9C%AA%E6%8E%A5%E5%85%A5Dashboard%E7%9A%84%E5%BA%94%E7%94%A8.md)、[接入Claude组织与usage接口解析额度](issue-00129_%E6%8E%A5%E5%85%A5Claude%E7%BB%84%E7%BB%87%E4%B8%8Eusage%E6%8E%A5%E5%8F%A3%E8%A7%A3%E6%9E%90%E9%A2%9D%E5%BA%A6.md)、[由Antigravity接替Gemini主动额度采集](issue-00184_%E7%94%B1Antigravity%E6%8E%A5%E6%9B%BFGemini%E4%B8%BB%E5%8A%A8%E9%A2%9D%E5%BA%A6%E9%87%87%E9%9B%86.md)、[支持选择Cookie来源浏览器](issue-00153_%E6%94%AF%E6%8C%81%E9%80%89%E6%8B%A9Cookie%E6%9D%A5%E6%BA%90%E6%B5%8F%E8%A7%88%E5%99%A8.md)、[通过Web接口获取MiniMax额度与套餐费用](issue-00244_%E9%80%9A%E8%BF%87Web%E6%8E%A5%E5%8F%A3%E8%8E%B7%E5%8F%96MiniMax%E9%A2%9D%E5%BA%A6%E4%B8%8E%E5%A5%97%E9%A4%90%E8%B4%B9%E7%94%A8.md)、[支持同一服务的多身份订阅](issue-00151_%E6%94%AF%E6%8C%81%E5%90%8C%E4%B8%80%E6%9C%8D%E5%8A%A1%E7%9A%84%E5%A4%9A%E8%BA%AB%E4%BB%BD%E8%AE%A2%E9%98%85.md)、[凭证缺失时继续尝试后续额度来源](issue-00038_%E5%87%AD%E8%AF%81%E7%BC%BA%E5%A4%B1%E6%97%B6%E7%BB%A7%E7%BB%AD%E5%B0%9D%E8%AF%95%E5%90%8E%E7%BB%AD%E9%A2%9D%E5%BA%A6%E6%9D%A5%E6%BA%90.md)、[调研TraeWork独立Provider接入](issue-00235_%E8%B0%83%E7%A0%94TraeWork%E7%8B%AC%E7%AB%8BProvider%E6%8E%A5%E5%85%A5.md)。'
updated-time: '2026-12-01T16:11:08+08:00'
updated-by: github.com/DDonlien
assignees:
  - github.com/DDonlien
---

# Description

## 当前需求与范围

共同范围与完整历史见[建立真实订阅额度的多来源获取与失败降级](issue-00091_%E5%BB%BA%E7%AB%8B%E7%9C%9F%E5%AE%9E%E8%AE%A2%E9%98%85%E9%A2%9D%E5%BA%A6%E7%9A%84%E5%A4%9A%E6%9D%A5%E6%BA%90%E8%8E%B7%E5%8F%96%E4%B8%8E%E5%A4%B1%E8%B4%A5%E9%99%8D%E7%BA%A7.md)；本文件保留以下独立目标的原文。

- [x] [0.2.0-DATA-B-016] Antigravity dashboard 端点（Antigravity 用 localhost probe，需本地运行）— `AntigravityDashboardProvider` 探测 language_server 端口和 csrf 后调用本地 GetUserStatus
- [x] 适配 Antigravity 2.x 本地 daemon 发现文件（`~/.gemini/antigravity/daemon/*.json`）与 `X-Antigravity-Csrf-Token` / `X-Codeium-Csrf-Token` 双请求头，禁用本地回环代理劫持，解析多 bucket 窗口与 `planStatus.planEnd`，并在摘要解析失败时降级到 `GetUserStatus`
- [x] `AntigravityCLISessionProvider` 启动临时 `agy` 子进程时继承 macOS 系统代理并设置 `AGY_CLI_DISABLE_AUTO_UPDATE=true`
- [x] 移除 Antigravity 失效的嵌入式 WebView 授权入口与 headlessDOM 过期日来源，避免诱导用户点击无法通过 Google Passkey/指纹登录的 WebView
- [ ] 用户真机实测验收（验证 Antigravity 2.x 无需 WebView 无感刷新出真实额度与档位）

## 检查与验收边界

本次已完成代码实现、单元测试与编译检查；真机运行与视觉/交互验收待用户确认。

# Comments

## 20261201-161108_Antigravity_Gemini-4-Neon-XHigh-UNKNOWN

修复 Antigravity 2.x 本地无感刷新失败以及误弹失效 WebView 授权的问题：
- 根因定位：`AntigravityDashboardProvider` 原先只查找 `language_server_macos` 并从进程命令行抓取 `csrf_token`，无法匹配 Antigravity 2.x 的 `language_server` 二进制与 `~/.gemini/antigravity/daemon/*.json` 发现机制；`AntigravityCLISessionProvider` 在 GUI App 启动 `agy` 时未注入 macOS 系统代理导致请求上游失败；同时 `SubscriptionExpirySources` 仍为 Antigravity 挂着 `.headlessDOM`，导致面板持续显示无法完成 Google Passkey/Touch ID 登录的「打开 WebView 授权」。
- 实现改动：
  - `macos/Sources/QuotaBar/AntigravityDashboardProvider.swift`：新增 `~/.gemini/antigravity/daemon/*.json` 存活 daemon 发现与进程回退兼容、同时发送 `X-Codeium-Csrf-Token` / `X-Antigravity-Csrf-Token`（去掉 URL query 中的 `?csrf=`）、回环 URLSession 显式禁用代理、解析每组全部 buckets 及 `planStatus.planEnd`、摘要不可解析时降级 `GetUserStatus`。
  - `macos/Sources/QuotaBar/AntigravityCLISessionProvider.swift`：通过 `CFNetworkCopySystemProxySettings()` 为 `agy` 子进程注入未设置的代理环境变量并禁用自动更新。
  - `macos/Sources/QuotaBar/WebAuthorizationController.swift`、`SubscriptionExpirySources.swift`、`MenuView.swift`：移除 Antigravity 的 WebView 授权入口与 headlessDOM 来源。
  - 新增/更新测试：`AntigravityDashboardProviderTests.swift`、`AntigravityCLISessionProviderTests.swift`、`HarvestersTests.swift`。
- 版本号：`VERSION` 由 `0.11.2` bump PATCH 至 `0.11.3`（修复 Antigravity 本地刷新与首次展开菜单显示缺陷，未新增 Provider 或破坏性变更），并同步更新 `site/src/pages/changelog.astro` 与 `site/src/i18n/dict.ts`。
- 检查结果：`make test`（284 tests in 55 suites）全部通过，`make build` 编译通过；待用户在真机启动验证。

> [本次会话](conversation://e6509938-fa48-4164-a60e-2c857b3cb16b)

---

## 历史记录-时间未记录

原迁移条目的历史Comments完整保留于[同源历史](issue-00091_%E5%BB%BA%E7%AB%8B%E7%9C%9F%E5%AE%9E%E8%AE%A2%E9%98%85%E9%A2%9D%E5%BA%A6%E7%9A%84%E5%A4%9A%E6%9D%A5%E6%BA%90%E8%8E%B7%E5%8F%96%E4%B8%8E%E5%A4%B1%E8%B4%A5%E9%99%8D%E7%BA%A7.md#comments)，不从历史日志新增完成标记。

原记录时间、具体执行 Agent、模型与原会话未记录，未补造。

## 20261024-070408_Agent

原记录标题：2026-10-24 07:04:08 UTC — Agent（任务命名与语义整理）

按具体原语言任务命名；类型与原ID保留在properties。将独立目标分开，实施与验收子步骤保持同组；历史Comments保留一次并链接共享。实施版本未核实，省略文件名版本后缀；本次未执行产品或代码验收。

原记录未提供完整 Agent / 模型详情及原执行会话链接，未补造。

## 20261024-162234_Codex

按用户最新手写模板迁移属性和正文结构，保留任务语义、来源、原始状态及历史内容；本次未重新执行业务验收。

原版本关联记录（照录来源，不将本次文档迁移提交当作业务实施提交）：
- 实施提交：未核实（当前仅核对迁移文档；来源快照、当前HEAD和文档迁移提交均不替代业务实施提交）。

本次执行环境未提供具体模型标识，未补造 Model-Detail。

[本次文档迁移对话](codex://threads/01a157b3-610c-73b4-ae06-163c0f8490d3)
