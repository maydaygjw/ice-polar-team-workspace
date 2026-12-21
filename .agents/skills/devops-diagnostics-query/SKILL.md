---
name: devops-diagnostics-query
description: 面向本工作区 dev、prod 环境的只读故障诊断与运营数据查询，涵盖线上统计核对、只读数据库查询、请求路由与运行版本核验、应用日志检索、Arthas 观测及 DevOps 移交。用户要求排查环境或部署故障、追踪失败请求、查询或核对线上运营数据、采集故障证据或准备移交时使用；普通代码调试和应用部署不使用本技能。
---

# DevOps 故障诊断与只读数据查询

用于 dev、prod 环境的**故障诊断**与**运营数据只读查询**；具体命令与核对细节按需查阅 [诊断与查询参考](references/diagnostics-and-query.md)。部署执行按 [部署与交接手册](../../../governance/PLAYBOOKS/deployment.md) 处理，不依赖工作区其他运维脚本或环境配置。

## 操作红线

- **生产只读**：不得在 prod 触发部署、回滚、迁移、数据修复、凭据轮换、重启、改配置或调日志级别；变更整理证据交人工审批。
- **职责边界**：诊断和查数时不修改业务代码、跨仓契约或迁移定义；故障未按原始请求复验前不得报告“已恢复”。
- **防凭据泄露与脱敏**：禁止 `cat` 环境文件，禁止执行 `env`、`printenv`、`set`、`set -x`、完整 `docker inspect` 或读取 `/proc/<pid>/environ`；不在命令行、日志、查询结果或报告中输出密码、Token、Cookie、完整密钥、未脱敏手机号及个人信息，不整段粘贴原始请求体、完整日志或大批量敏感明细。

## 工具与环境速查

基础工具：Bash/Zsh、Git、SSH、curl、Python（技能内 `.venv` + `requirements.txt`）；容器排查需 Docker CLI，Arthas 观测需目标镜像已预装。

先加载技能内置环境配置（不要读取工作区其他环境文件）：

```bash
set +x
source .agents/skills/devops-diagnostics-query/scripts/load-env.sh
load_ops_env dev   # 或 prod
```

| 用途 | 环境变量 / 工具 | 注意事项 |
|---|---|---|
| 数据库只读查询 | `scripts/query-readonly-db.py`（继承 `DB_HOST`、`DB_PORT`、`DB_NAME`、`DB_CHARSET`、`DB_USER`、`DB_PASSWORD`） | 支持参数化单条 `SELECT` 及只读 `WITH ... SELECT`（CTE），最多返回 200 行；连库前核实目标数据源（`prod.env` 为外网 RDS，容器可能用内网地址） |
| 应用 / 访问日志 | `${YSHOP_SERVER_LOG_FILE}`、`${YSHOP_ACCESS_LOG_FILE}` | 变量为空时从运行实例确认；容器需同时核对卷挂载与 stdout/stderr |
| 标准输出 / 定时任务 | `${YSHOP_ACCESS_STD_OUT}`、`${YSHOP_ACCESS_JOB_LOG_FILE}` | AdaPay 外部请求与响应报文从标准输出检索 |
| Phoenix LLM 调用链 | Phoenix MCP：`https://phoenix.holuntech.cn/mcp`；认证变量 `PHOENIX_API_KEY`；项目 `yshop-agent-service-dev` / `yshop-agent-service-prod` | API Key 由 Codex MCP 配置注入，不从此技能环境文件读取或输出；项目名按应用 profile 核实 |

## 工作路径（按任务分流）

### 路径 A：运营数据只读查询

适用于线上业务统计、运营核数、订单/活动/会员数据只读查询（无需走查日志、查进程流程）：

1. **确认口径与加载环境**（见参考 §1、§4）
   明确目标环境（dev/prod）、租户、时间范围及时区（统一 `Asia/Shanghai`）、状态枚举、逻辑删除（如 `deleted=0`）及统计口径；通过 `load_ops_env` 仅加载目标环境，并核实对应数据源。
2. **构造只读查询**（见参考 §4）
   优先使用聚合查询（`COUNT`/`SUM`/`GROUP BY`）或只读 CTE（`WITH ... SELECT`）；明细查询只选必要字段并带租户、时间/主键过滤与 `LIMIT`，超过 200 行时按时间或主键分批，不拉全表。
3. **执行并核对定义**
   使用 `scripts/query-readonly-db.py` 参数化执行；对字段含义、状态值或业务筛选规则存疑时，对照对应运行版本代码核实后再出数。
4. **脱敏输出结果**
   以简洁表格或汇总呈现结果，并注明：**目标环境、统计时间范围与时区、租户与关键筛选条件、是否触发 200 行截断**；手机号等敏感信息必须脱敏。

### 路径 B：环境故障诊断

适用于线上报错、请求失败、部署验收或行为异常排查：

1. **界定故障并加载环境**（见参考 §1）
   记录环境、请求时间及时区（统一 `Asia/Shanghai`）、域名、方法与路径、租户及业务标识、客户端状态、脱敏响应和影响范围。信息不足时先用现有证据推进并注明限制；通过 `load_ops_env` 仅加载目标环境。
2. **确认链路与运行版本**（见参考 §1、§3）
   按 **域名 → DNS/入口 → 网关/Nginx → upstream → 进程/容器 → 实际数据源** 核实目标（必要时排除本机代理影响），不可凭域名后缀或环境文件名推断环境。确认进程/容器形态、启动参数、profile、JAR/镜像 SHA-256、内嵌 commit 与外置配置后，再对照同 commit 代码分析。
3. **限量采集日志与只读数据**（见参考 §2、§4）
   从运行实例确认日志路径，按时间、URL、业务标识和消息限量检索当前及轮转 `.gz` 日志；注意 `ServiceException` 可能记为 `INFO`、HTTP 200 也可能包装业务错误，不可只筛 `ERROR` 或仅凭状态码判断成功。查库使用 `scripts/query-readonly-db.py` 执行参数化只读查询，保留租户、逻辑删除、状态、权限条件与 `LIMIT`。
4. **按需深入观测**（见参考 §2、§5）
   - **dev 临时调级**：仅限已确认的 dev 实例，经本机 Actuator 调单个 logger（勿经公网），结束后将 `configuredLevel` 恢复为 `null`。
   - **Arthas 观测**：日志不足以还原分支时，指定具体类和方法并用 `-n`/条件限次采样，禁止 `redefine` 或改变业务状态，采集后执行 `reset` 并 `stop`。
5. **归因、移交与复验**（见参考 §5）
   明确区分**已证实**、**待验证**与**无证据**（未查到不能写成“未发生”）。按归属移交：Java 后端 → `backend-agent`，管理后台/H5 → `frontend-agent`，DMS → `dms-agent`，路由/网络/进程托管/部署 → DevOps（生产变更由人工执行）。经授权处置后按原始请求复验，并检查关联数据、日志和副作用。

## 故障移交格式

运营查数按路径 A 第 4 步输出口径与脱敏结果即可；故障移交精简记录以下项（严禁包含敏感凭据或未脱敏个人信息）：

- **基本信息**：环境、故障时间（Asia/Shanghai）、影响范围与复现信息
- **链路与版本**：已确认的请求链路、运行实例、制品/commit 与相关配置
- **证据摘要**：脱敏日志片段与只读数据观察
- **结论分级**：已证实事实 / 待验证假设 / 缺失证据
- **后续建议**：负责 Agent 或操作人员及建议步骤（生产数据修复须附限定租户与主键的 SQL、影响行预查及回滚方案）
- **复验状态**：复验结果与未解决事项
