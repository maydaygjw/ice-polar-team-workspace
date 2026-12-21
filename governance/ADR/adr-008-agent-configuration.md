# ADR-008 · 独立智能体配置和通用执行

## 状态

提案，2026-12-21。

## 背景

Agent 提示词、通用输入、工具权限及调用预算需要可配置。该能力需要独立于业务模块，以便不同业务在自己的授权和 MCP 工具上复用。

## 决策

Admin「系统 → 智能体管理」作为静态菜单直连 yshop-agent-service。Agent 服务管理自身配置、存储和调试 API。其管理与运行不调用 yshop-server 或任何业务模块。LLM 使用网关默认模型，MCP 地址、凭证和工具 allowlist 来自 application 配置。输入参数只按通用 Schema 校验，业务认证和授权由接入方或 MCP 工具承担。

| 方案 | 主要收益 | 代价 |
|---|---|---|
| Agent 服务独立配置和执行 | 无业务模块依赖，可跨业务复用 | Admin 与 Agent Service 需建立独立认证、存储及部署配置 |
| 配置放入 yshop-server 业务模块 | 可复用现有菜单与权限 | 增加业务耦合，违反通用模块隔离要求 |
| 每个 Agent 静态写代码 | 开始简单 | 新增 Agent 都要加业务分支和重新部署 |

## 影响

Admin 只增加静态菜单及页面和直连 Agent Service 的客户端。Agent Service 增加通用管理 API 和自有配置持久层。数据库迁移属于 Agent Service 自己的部署。MCP 工具地址和密钥仍只在服务端 application 配置。业务 Agent 与 MCP 服务需另行接入，不能由本功能绕过其授权。

## 相关

[技术设计](../feature-docs/2026-12-21-agent-configuration/technical-design.md) · [契约草案](../feature-docs/2026-12-21-agent-configuration/contract-changes.md)
