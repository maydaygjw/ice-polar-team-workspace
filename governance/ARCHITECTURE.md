# 系统架构

## 外部系统

| 系统 | 职责 | 访问方式 |
|------|------|----------|
| 微信支付 | C 端支付 | 后端 SDK + 回调 |
| 支付宝 | C 端支付 | 后端 SDK + 回调 |
| AdaPay | C 端支付 + 分账结算 | 后端 SDK + 回调 |
| 企业微信 | 客户联系与客户群同步 | 后端 HTTPS API；CorpID 与客户联系 Secret 仅服务端配置 |
| 阿里云百炼 | 管理端商品 AI 图片生成 | 后端 HTTP API；API Key 仅服务端配置 |
| Higress | Agent Service 使用的 LLM 和 MCP 网关 | 业务工具由对应 MCP 服务自行实施认证和数据授权。Agent 通用配置设计见 [ADR-008 提案](ADR/adr-008-agent-configuration.md) |

## 业务层级

```
租户 → 部门 → 商圈 → 门店 → 订单 / 设备 / 商品 / 收支 / 提现
```

- 每个租户有且只有一个默认商圈。
- 一个部门可管理多个商圈；一个商圈只能归属一个部门。
- 一个门店只能归属一个商圈，并保存继承的部门标识。
- 门店管理员通过独立关联表管理；旧的单一管理员字段已废弃。
- 门店范围查询使用多个门店标识，不再使用单一门店标识。

## 多租户与数据权限

- 所有业务记录按租户隔离。
- 需要部门级数据权限的业务记录，必须携带部门标识。
- 商圈标识在写入业务记录时从门店派生。
- 历史业务记录一旦生成不可变更；回填字段不得改变业务状态或财务数值。

## 契约

影响多模块、多仓库、多系统或外部依赖的变更，必须由 Architecture Agent 审批并记录。

### 契约层级

| 层级 | 文件 | 范围 |
|------|------|------|
| Platform | `ARCHITECTURE.md`（本章节） | 通用规则、模块边界、依赖、外部系统 |
| Feature | `governance/feature-docs/{YYYY-MM-DD}-{feature}/contract-changes.md` | 单个功能的 API 语义、DTO、权限规则 |
| Machine | `governance/CONTRACT/*.json` | OpenAPI / AsyncAPI，自动收集 |

### 什么算契约

API、事件/MQ、数据库 schema、模块依赖、Maven/前端依赖、第三方库、外部系统、安全边界。

### 模块依赖规则

**跨模块调用必须通过 `-api`，禁止直接依赖 `-biz`。**

```
module-a-biz ──→ module-b-api（接口 + DTO）
                      ↑
              module-b-biz（实现）
```

### API 前缀

| 客户端 | 前缀 |
|--------|------|
| 管理后台 | `/admin-api/...` |
| C 端 / 小程序 | `/app-api/...` |
| 第三方业务 OpenAPI | `/open-api/...`；OAuth2 token 使用 `/open-api/oauth2/...`，版本化业务接口使用 `/open-api/v1/...` |
| 支付渠道回调 | 由对应支付渠道配置的后端回调路由处理；不作为第三方业务 OpenAPI，也不因新增 `/open-api` 前缀迁移 |

### 通用响应

```json
{ "code": 0, "data": {}, "msg": "success" }
```

### 核心实体 ID 类型

| 实体 | ID 类型 |
|------|---------|
| 后台用户 / C 端用户 / 租户 / 部门 / 商圈 / 门店 / 商品 / 分类 | Long |
| 订单 | String(32) |

### 依赖登记册

| 端 | 类别 | 代表依赖 | 版本 |
|----|------|----------|------|
| 后端 | 基础框架 | Spring Boot | `3.2.2` |
| 后端 | ORM / 多租户 | MyBatis Plus / dynamic-datasource | `3.5.5` / `4.3.0` |
| 后端 | 缓存 / 锁 | Redisson / lock4j | `3.26.0` / `2.2.7` |
| 后端 | MQ | RocketMQ Spring Boot Starter | `2.3.0` |
| 后端 | 微信生态 | weixin-java-pay / wx-java-mp / wx-java-miniapp | `4.6.0` |
| 后端 | 支付聚合 | egzosn pay / holuntech pay-java-adapay | `2.14.9` / `2.14.14-SNAPSHOT` |
| 前端 | 框架 / 构建 | Vue / Vue Router / Pinia / Vite / TypeScript | `3.4.21` / `4.3.0` / `2.1.7` / `5.1.4` / `5.3.3` |
| 前端 | UI / 工具 | Element Plus / Axios / ECharts / Dayjs | `2.6.1` / `1.6.8` / `5.5.0` / `1.11.10` |
| 小程序 | — | 原生微信小程序，AppID `wx4df64c96e6540b4e` | — |

### 数据库 Schema 契约

- MySQL Schema 的目标标准为 `utf8mb4` / `utf8mb4_0900_ai_ci`，覆盖数据库默认值、表默认值和字符字段。现有环境按迁移计划逐步对齐；新建表必须显式声明 `DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci`，不得依赖环境默认值。有明确大小写或重音敏感业务语义的字段，须在 ADR 中记录例外和原因。
- 跨表等值比较、关联或唯一约束涉及同一业务标识时，相关字符字段必须使用相同字符集和排序规则。修改已有字符集或排序规则时，先检查外键、唯一索引冲突、尾随空格语义、索引长度及表重建影响，并在 dev 验证后再发布 prod。
- 后端数据库变更统一使用 Flyway，新增迁移必须放在 `backend/sql/migrations/`，文件名使用 `V<版本>__<描述>.sql`，例如 `V2026102101__wecom_customer_admin_enabled.sql`。版本须高于当前最高迁移版本；并行开发时先核对目录中的最高版本，避免冲突。
- Flyway 迁移由独立的 `db-migrator` 工具执行，应用启动不自动迁库。新增迁移应合入功能分支并随版本发布；已执行的迁移不可修改或删除，需要修正时新增更高版本迁移。
- 同一特性的后续变更可以合并到尚未执行的迁移；迁移一旦执行，后续变更必须新增版本，不能覆写历史脚本。
- 禁止直接修改基线 SQL `backend/sql/yixiang-drink.sql`。历史 `backend/sql/upgrade-*.sql` 属于旧升级流程，新变更不得沿用该格式或放在 `backend/sql/` 根目录。
- 破坏性变更必须提供经评估的回滚迁移或明确的回滚方案；不得通过删除 Flyway 历史记录或修改已执行脚本回滚。
- 业务表必须含租户标识；需部门过滤的表含部门标识。
- 订单等业务 ID 使用 String(32)。
- 历史字段不可变。

## 设备架构契约

### 调用边界

**小程序禁止直接调用 DMS。**

```
小程序 ──→ yshop-drink 后端 ──→ icepolar-dms
```

### 接口结构

完整 API 定义以 OpenAPI JSON 快照为准：`governance/CONTRACT/backend-api.json`、`governance/CONTRACT/icepolar-dms-api.json`。
