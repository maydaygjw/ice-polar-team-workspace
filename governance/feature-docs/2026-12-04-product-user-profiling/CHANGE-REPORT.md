# 变更交付报告：商品画像与用户画像（一期）

## 业务结果

完成一期「商品画像 + 用户画像」闭环落地：
- 支持管理员在后台配置筛选参数、手动触发历史商品筛选入池、单个/批量调用 DashScope 模型生成结构化商品画像并查看详情；
- 支持管理员配置用户画像参数、手动触发近 30 天有效订单用户画像重算（自动过滤 `price <= 0` 的噪声明细），并在管理端分页检索与查看用户偏好详情。

## 影响仓库与工作区

- `backend`（分支 `feat/product-user-profiling`，worktree `.worktrees/backend-product-user-profiling`）：
  - 新增迁移：`sql/migrations/V2026120401__product_user_profiling.sql`
  - `yshop-module-product-api` / `yshop-module-product-biz`：标准分类常量、跨模块 `ProductProfileApi`、参数化筛选、`ProductProfileLlmClient`、商品画像 CRUD 与生成接口。
  - `yshop-module-order-api` / `yshop-module-order-biz`：`OrderProfileQueryApi`（近 N 天有效支付订单及清洗后明细查询）。
  - `yshop-module-member-api` / `yshop-module-member-biz`：用户画像配置、确定性权重计算与管理接口。
- `admin`（分支 `feat/product-user-profiling`，worktree `.worktrees/admin-product-user-profiling`）：
  - 新增 API：`src/api/mall/product/profile.ts`、`src/api/member/recommendProfile/index.ts`
  - 新增页面：`src/views/mall/product/productProfile/index.vue`（及 `taxonomyLabels.ts`）、`src/views/member/recommendProfile/index.vue`
- `governance`：`governance/feature-docs/2026-12-04-product-user-profiling/` 全套流程文档。

## 契约与迁移

- 详见 [contract-changes.md](contract-changes.md) 与 `sql/migrations/V2026120401__product_user_profiling.sql`（新增 4 张表及「商品 → 商品画像」「会员 → 用户画像」菜单权限）。

## 验证结果

- `backend`：目标模块编译与 4 个新增单测全部通过（详见 [test-notes.md](test-notes.md)）。
- `admin`：`NODE_OPTIONS="--max-old-space-size=8192" pnpm build:prod` 通过。

## 残余风险

- 需在目标环境执行 Flyway 迁移并确认 `DASHSCOPE_API_KEY`（或 `application-*.yaml` 中对应 Key）可用。
- 二期再接入定时自动调度、月销量重算、推荐排序与小程序端埋点。

## 建议 PR 标题与描述

- **Backend PR 标题**：`feat(profile): 实现一期商品画像与用户画像管理能力`
- **Admin PR 标题**：`feat(profile): 新增商品画像与用户画像管理页面`
