# Change Report: cross-region-billing-template

## Summary

- 复用 `yshop_pay_billing_template.business_region_id = NULL` 作为跨商圈模板，补齐并严格落实 4 层覆盖优先级：`指定商圈+店铺标签 > 指定商圈 > 跨商圈+店铺标签 > 跨商圈（全局默认）`，同层按 `priority DESC, id ASC`。
- 修复 `BillingTemplateDslMapper.selectDefault` 未过滤 `shop_tag_id` 导致“跨商圈+店铺标签”模板误命中全部无商圈模板店铺的缺陷。
- 优化管理端计费模板页文案（“跨商圈”、占位提示与优先级说明），并修复新增弹窗未重置 `shopTagId` 的问题。

## Repositories

- `backend`：
  - `BillingSettlementMapper.java`
  - `BillingSettlementMapper.xml`
  - `BillingTemplateDslMapper.java`
  - `BillingSettlementServiceImpl.java`
  - `BillingSettlementServiceImplTest.java`
- `admin`：
  - `src/views/finance/billing-template/index.vue`
- workspace（治理文档）：
  - `governance/feature-docs/2026-12-28-cross-region-billing-template/`

## Contracts

- N/A（无 API、DB、MQ、权限或外部系统契约变化）

## Verification

- `mvn -pl yshop-module-pay/yshop-module-pay-biz -am test -Dtest=BillingSettlementServiceImplTest,BillingTemplateServiceImplTest,BillingSettlementMapperXmlTest -Dsurefire.failIfNoSpecifiedTests=false`：新增 3 个测试通过，`BillingTemplateServiceImplTest` 与 `BillingSettlementMapperXmlTest` 通过；4 个既有测试因缺少 `orderType` 失败（与本次改动无关）。
- `NODE_OPTIONS=--max-old-space-size=8192 pnpm ts:check`：全仓存在既有 TS 错误，本次修改文件 `src/views/finance/billing-template/index.vue` 为 0 错误。
- `pnpm build:prod`：通过。
- 未执行：真实 MySQL + 浏览器 E2E 联调。

## Risks

- 存量若已配置 `business_region_id IS NULL AND shop_tag_id IS NOT NULL` 或同商圈低优先级标签模板，上线后匹配结果将按新 4 层规则生效。
- 历史已生成应收应付记录不受影响。

## Suggested PR

- **Title**：`fix(billing): 补齐跨商圈计费模板四层覆盖匹配规则`
- **Commit / Push / PR**：未执行（等待用户授权）
