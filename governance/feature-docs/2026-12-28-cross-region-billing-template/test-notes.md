# 测试与验证记录

## 执行的验证命令

| 命令 | 结果 | 说明 |
|---|---|---|
| `(cd backend && mvn -pl yshop-module-pay/yshop-module-pay-biz -am test -Dtest=BillingSettlementServiceImplTest,BillingTemplateServiceImplTest,BillingSettlementMapperXmlTest -Dsurefire.failIfNoSpecifiedTests=false)` | 部分通过（23 run, 4 pre-existing failures） | 编译全部通过；新增 3 个跨商圈/覆盖优先级用例全部通过；`BillingTemplateServiceImplTest`、`BillingSettlementMapperXmlTest` 全部通过。 |
| `(cd admin && NODE_OPTIONS=--max-old-space-size=8192 pnpm ts:check)` | 既有错误（目标文件 0 错误） | 默认 4GB 堆内存 OOM；8GB 下全仓存在既有 TS 错误，但本次修改的 `src/views/finance/billing-template/index.vue` **0 错误**。 |
| `(cd admin && pnpm build:prod)` | 通过 | Vite 生产构建成功（`Build successful. Please see dist directory`）。 |

## 新增单测覆盖（`BillingSettlementServiceImplTest`）

- `calculate_regionTemplateMatched_skipsCrossRegionAndDefault`：通过
- `calculate_regionTemplateMissed_fallsBackToCrossRegionShopTagTemplate`：通过
- `calculate_shopWithoutRegionAndCrossRegionTagMiss_fallsBackToGlobalDefault`：通过

## 既有失败项（未在本次改动中修改）

`BillingSettlementServiceImplTest` 中以下 4 个既有测试失败，原因是测试构造 `BillingOrderDataDTO` 时未设置 `orderType`，在进入模板匹配前已被 `isReceivablePayableOrder(order)` 过滤：

- `calculate_currentMerchantSubsidyIsLimitedByNonMerchantShares`
- `calculate_successRecordWithFailedSharing_canRecalculate`
- `calculate_merchantSubsidyIsDeductedProportionallyAndKeepsPartyTypesSeparate`
- `calculate_zeroAmountFeeBearer_movesFeeBearerToNextPositiveParty`

## 未执行项及原因

- 真实 MySQL 端到端 SQL 校验：当前本地环境未运行集成数据库测试，需在测试环境部署后核验以下场景：
  1. 同商圈下低 `priority` 的商圈+标签模板覆盖高 `priority` 的商圈默认模板；
  2. 跨商圈+标签模板仅命中带标签店铺，不命中无标签店铺；
  3. 管理端新增/编辑/复制/切换跨商圈模板及标签重置行为。
