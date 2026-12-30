# BACKLOG-015: 租户套餐菜单权限保存耗时过长导致超时报错

## Metadata

| Field | Value |
|-------|-------|
| ID | BACKLOG-015 |
| Title | 租户套餐菜单权限保存耗时过长导致并发超时报错 |
| Status | `ready` |
| Priority | `P1` |
| Created | 2026-12-30 |
| Author | devops-agent（用户报障排查后沉淀） |
| Tags | performance, redis, tenant-package, permission, backend |

## Problem / Need

在管理后台保存租户套餐的菜单权限时，接口响应极其缓慢（prod 实测耗时约 151 秒），期间用户若重复点击保存会触发数据库超时报错，影响平台管理员对租户套餐权限的日常配置体验与可靠性。

- **当前遇到了什么问题**：保存套餐 `111`（普通套餐）菜单权限时，首次请求耗时 151 秒才返回成功；用户约 50 秒后重试提交，第二次请求等待 10 秒后报错。
- **谁受到了影响**：平台超级管理员，以及后续被该套餐绑定的所有租户。
- **在什么场景下出现**：修改已绑定多个租户（或角色）的租户套餐菜单权限并保存时必现，耗时随受影响角色数线性放大。

## Context

### 2026-12-30 prod 排查证据（时间统一 `Asia/Shanghai`）

- **环境与制品**：prod `yshop-server`（`registry.cn-shanghai.aliyuncs.com/holuntech-yshop/yshop-backend:20261229181903`，容器 label `org.opencontainers.image.revision=unknown`；代码分析基于当前工作区源码，与线上日志及 SQL 表现一致）。
- **数据规模**：
  - 套餐 `111` 绑定了 6 个租户（`152~157`），各含 1 个 `tenant_admin` 角色（`141~146`）。
  - `system_role_menu` 有效 3,670 行 / 总计 4,364 行；`system_menu` 691 行。
- **更新方式核实**：
  - **数据库层为增量更新**：`PermissionServiceImpl.assignRoleMenu` 会对比 DB 已有 `menuIds` 与入参，只新增/删除差异项。本次 6 个角色各自仅新增了 3 行（`474 -> 477`，无删除行）。
  - **Redis 缓存层为全量扫描清空**：`assignRoleMenu` 标注 `@CacheEvict(value = RedisKeyConstants.MENU_ROLE_ID_LIST, allEntries = true)`。
- **耗时与报错时间线**：
  - 首次请求（`http-nio-8888-exec-2`）于 `10:40:15` 开始，逐个同步 6 个租户角色，**每个角色从 DB 写入告警到方法返回固定耗时 ~25.1s**（`10:40:15.602` → `10:40:40.714`、`10:40:40.726` → `10:41:05.865` ... `10:42:21.391` → `10:42:46.543`），`access.log` 记录 `status=200 durationMs=151004`（最终成功）。
  - 重试请求（`http-nio-8888-exec-10`）执行 `UPDATE system_tenant_package ... WHERE id = 111 AND deleted = 0` 时被首次请求的长事务行锁阻塞，于 `10:41:14.854`（`durationMs=10032`）触发 `CommunicationsException: Communications link failure (10,009 ms)`。

### 已识别的性能瓶颈与隐患

1. **主瓶颈：循环内反复全量 `SCAN` Redis 缓存**
   - `YshopCacheAutoConfiguration` 使用 `BatchStrategies.scan(yshopCacheProperties.getRedisScanBatchSize())`，`YshopCacheProperties` 默认 `redisScanBatchSize = 30` 且配置未覆盖。
   - 每次调用 `assignRoleMenu` 都触发一次 `allEntries = true` 全库 `SCAN COUNT 30`（实测单次 ~25s），6 个角色串行执行 6 次累计 ~151s。
2. **事务粒度过大**
   - `TenantPackageServiceImpl.updateTenantPackage` 的 `@DSTransactional` 包裹了 `UPDATE system_tenant_package` + 全部租户循环 + Redis `SCAN`，导致行锁长期持有，并发/重试请求直接超时。
3. **菜单变更判断对顺序敏感**
   - `TenantPackageServiceImpl.java:57` 使用 `!CollUtil.isEqualList(...)` 判断菜单是否变化；若仅顺序变化也会误触发全量租户同步及多次 Redis `SCAN`。
4. **表索引缺失（长期隐患）**
   - `system_role_menu` 当前仅存在 `PRIMARY (id)` 主键索引，无 `(role_id)` / `(menu_id)` 二级索引，按角色或菜单增删查均走全表扫描。
5. **批量写入未生效（大批量变更时会被放大）**
   - prod JDBC URL 未包含 `rewriteBatchedStatements=true`，且 `BaseMapperX.insertBatch` 调 `Db.saveBatch` 在 `@DSTransactional` 下每次均打印 `SqlSession Transaction not enabled`。

### 待验证项

- prod Redis 当前总 key 数量及 `menu_role_id_list:*` key 数量（本次排查未直连 Redis 采样）。
- 线上镜像 `20261229181903` 对应的精确 Git commit SHA。

## Proposed Solution Direction

> 注：以下为方向性修复建议，具体技术设计与实施细节在功能工作流中完成。

1. **缓存驱逐优化（解决 25s × N 主瓶颈）**
   - 避免在租户/角色循环内反复执行 `allEntries = true` 全量清空；改为收集受影响角色实际变更的 `createMenuIds ∪ deleteMenuIds`，在循环外**按变更 `menuId` 精准删除**对应缓存 key（或在循环外统一清理一次）。
   - 结合 prod Redis 键规模评估适当调大 `yshop.cache.redis-scan-batch-size`（如 500~1000），避免其他 `allEntries = true` 场景同样退化。
2. **缩小事务范围 & 修复变更判断**
   - 将 Redis 缓存驱逐移出数据库事务（如 `afterCommit` 或事务外执行），避免外部 I/O 拖长数据库行锁持有时间。
   - `updateTenantPackage` 中改用无序集合比较菜单是否发生变化（而非 `isEqualList`）。
3. **数据库与批量写入优化（后续改进）**
   - 为 `system_role_menu` 补充二级索引（至少 `(role_id)`、`(menu_id)`）。
   - 评估在 JDBC URL 添加 `rewriteBatchedStatements=true` 并排查 `Db.saveBatch` 在 `@DSTransactional` 下的 `Transaction not enabled` 告警。
4. **管理后台交互防护（可选）**
   - 在保存租户套餐接口请求期间禁用重复提交按钮，减少并发重试导致的锁等待报错。

## Acceptance Criteria

- [ ] 在 prod 等效数据规模下，修改租户套餐 `111` 菜单权限（涉及 6 个租户/角色）时，保存接口耗时从 ~151s 降至可接受范围（目标亚秒级至数秒级）。
- [ ] 更新套餐时不再于循环内反复触发 `menu_role_id_list` 的全量 Redis `SCAN`，且缓存清理不占用 `system_tenant_package` 行锁事务。
- [ ] 仅调整 `menuIds` 顺序不改变集合内容时，不触发全量租户角色同步与缓存驱逐。
- [ ] `system_role_menu` 补充二级索引方案并完成评估/迁移（避免后续数据增长后全表扫描）。
- [ ] 修复后按原场景复验（修改套餐并连续保存/验证权限生效），无 `CommunicationsException` 超时报错。
