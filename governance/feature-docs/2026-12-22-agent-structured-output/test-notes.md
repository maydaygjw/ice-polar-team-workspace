# 验证记录

## 实现阶段

- `cd backend/yshop-agent-service && mvn -q -DskipTests package`：通过。
- `cd backend/yshop-agent-service && mvn -q -Dtest=AgentSchemaValidatorTest test`：通过；新增嵌套数组/对象、必填、枚举、数值边界和额外字段拒绝用例。
- `git diff --check`：通过。
- `cd admin && pnpm ts:check`：Node 默认堆约 4 GB 时 OOM；提高到 8 GB 后完整类型检查运行结束，但仓库已有大量全局类型错误。针对本次涉及的 Agent API 和两个 Drawer 文件过滤检查，没有匹配到新增类型错误。
- 尚未在 dev Higress 路由执行真实模型请求；模型对 `response_format` 与 MCP 工具调用组合的兼容性仍需环境验证。

## dev 部署验收

- agent-service 流水线 `1424480` / run `27`：`SUCCESS`，构建及部署阶段均成功；记录部署 commit `bb33f94f`。
- Admin 流水线 `1409672` / run `189`：`SUCCESS`，构建及部署阶段均成功；部署提交为 admin `d934e86`。
- `https://yshop-agent-dev.holuntech.cn/actuator/health` 返回 `UP`；`/actuator/info` 返回空对象，当前环境未暴露运行 commit 信息。
- `https://admin-yshop-dev.holuntech.cn/` 返回 HTTP 200。
