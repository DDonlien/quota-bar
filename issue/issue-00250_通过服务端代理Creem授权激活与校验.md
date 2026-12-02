---
uid: "00250"
title: 通过服务端代理Creem授权激活与校验
id: 0.15.0-BE-A-000
type: BE
status: 已完成（沿用原需求记录；本轮未重新执行产品验收）。
版本管理: Git。
来源: '`REQUIREMENTS.md` @ `211555173930360a07f45b8f9662463ed7519dba`；标题路径：任务清单 / Phase - v0.15.0 - 7 天试用 + Creem 授权激活 + 发布链路迁移到 Vercel Blob / sub/main: Creem 激活的服务端代理（Vercel）。'
原稳定 ID: '`0.15.0-BE-A-000`, `0.15.0-BE-A-001`, `0.15.0-BE-A-002`；不改写或重编号这些既有 ID。'
updated-time: '2026-12-02T13:35:00+08:00'
updated-by: github.com/DDonlien
assignees:
  - github.com/DDonlien
---

# Description

## 当前需求与范围

- [x] [0.15.0-BE-A-000] 新增 `api/activate.mjs`：`POST {key, instanceName}` → 服务端带 `CREEM_API_KEY` 调 `POST https://api.creem.io/v1/licenses/activate` → 回传精简结果（`status`/`instanceId`/`expiresAt`/`activation`/`activationLimit`），绝不回传或记录 API key；入参做长度与字符校验，避免被当成任意转发代理
- [x] [0.15.0-BE-A-001] 新增 `api/validate.mjs`：`POST {key, instanceId}` → 代理 `POST https://api.creem.io/v1/licenses/validate`，供 App 定期复验
- [x] [0.15.0-BE-A-002] 两个 endpoint 共用 `api/_lib/creem.mjs`（base URL、鉴权头、错误归一化）；`CREEM_API_KEY` 缺失时返回明确的 503 而不是 500，方便区分"没配环境变量"和"Creem 侧故障"
- [x] 服务端支持 `COMPLIMENTARY_LICENSE_KEYS` 环境变量白名单（逗号/换行分隔，SHA-256 + `timingSafeEqual` 比对），供作者自用或赠与密钥在不进仓库、不改客户端的前提下通过 `/api/activate` 与 `/api/validate` 永久激活和复验
- [ ] 用户在 Vercel 配置 `COMPLIMENTARY_LICENSE_KEYS` 并推送部署后，在客户端「偏好设置 → 激活」完成实机验收

## 检查与验收边界

本次已完成服务端代码实现与 Node.js 单元测试验证；线上 Vercel 环境变量配置、部署与客户端真机激活验收待用户执行。

# Comments

## 20261202-133500_Antigravity_Gemini-4-Neon-XHigh-UNKNOWN

在 Creem 代理接口基础上新增作者自用/赠与密钥服务端白名单：
- 实现改动：
  - `api/_lib/creem.mjs`：新增 `isComplimentaryKey`（读取 Vercel 环境变量 `COMPLIMENTARY_LICENSE_KEYS`，支持逗号/换行分隔多把密钥，过滤短于 8 位的无效项，使用 SHA-256 + `crypto.timingSafeEqual` 常量时间比对）、`complimentaryInstanceId` 与 `complimentaryClientPayload`。
  - `api/activate.mjs`、`api/validate.mjs`：通过基础参数校验后优先检查 `isComplimentaryKey(body.key)`，命中即返回 `{ ok: true, status: "active", instanceId, expiresAt: null }`，不调用 Creem，也不依赖客户端版本更新；未命中则照常转发 Creem。
- 版本号：仅改动服务端 `api/`，未修改 `macos/` 客户端，保持 `VERSION` 为 `0.11.3`（无需触发客户端版本递增）。
- 检查结果：通过 `node --test` 验证多密钥匹配、无效短项过滤、无 `CREEM_API_KEY` 时激活与复验返回 200 active、以及未知密钥回落 Creem 路径（2/2 passed）。待用户将随机生成的密钥填入 Vercel 环境变量并推送部署后实机验证。

> [本次会话](conversation://e6509938-fa48-4164-a60e-2c857b3cb16b)

---

## 20261023-174433_Agent

原记录标题：2026-10-23 17:44:33 UTC — Agent（文档迁移）

按原有功能 / 工作目标标题拆分需求，保留原 ID、勾选、依赖、最新补充及来源。没有稳定根 ID或旧 ID 在不同上下文重用时，采用由来源路径和标题确定的迁移 Issue ID，原 ID 仍在正文保留。完整旧内容可从来源版本读取；独有未提交内容的版本化副本见迁移映射。

原记录未提供完整 Agent / 模型详情及原执行会话链接，未补造。

## 20261024-070408_Agent

原记录标题：2026-10-24 07:04:08 UTC — Agent（任务命名与语义整理）

按具体原语言任务命名；类型与原ID保留在properties。原目标、实施与验收步骤及完整历史保持在同一文件。实施版本未核实，省略文件名版本后缀；本次未执行产品或代码验收。

原记录未提供完整 Agent / 模型详情及原执行会话链接，未补造。

## 20261024-162234_Codex

按用户最新手写模板迁移属性和正文结构，保留任务语义、来源、原始状态及历史内容；本次未重新执行业务验收。

原版本关联记录（照录来源，不将本次文档迁移提交当作业务实施提交）：
- 实施提交：未核实（当前仅核对迁移文档；来源快照、当前HEAD和文档迁移提交均不替代业务实施提交）。

本次执行环境未提供具体模型标识，未补造 Model-Detail。

[本次文档迁移对话](codex://threads/01a157b3-610c-73b4-ae06-163c0f8490d3)
