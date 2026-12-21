# 诊断与查询参考

本文件提供 [SKILL.md](../SKILL.md) 各步骤对应的命令模板与核对细节；操作红线与输出格式见 `SKILL.md`，生产发布边界见 [部署与交接手册](../../../../governance/PLAYBOOKS/deployment.md)。

## 1. 加载环境与核实链路

从 workspace 根目录加载目标环境并准备 SSH 参数：

```bash
env_name=dev # 改为 dev 或 prod
set +x
source .agents/skills/devops-diagnostics-query/scripts/load-env.sh
load_ops_env "$env_name" || exit 1

SSH_ARGS=()
[[ -n "${SSH_KEY_PATH:-}" ]] && SSH_ARGS=(-i "$SSH_KEY_PATH")
```

故障诊断时按以下顺序交叉核实实际链路，未确认前不以其他环境的日志或数据作结论：

**请求域名 → DNS/入口（排除本机代理影响） → 网关/Nginx 虚拟主机与 upstream → 进程或容器 → 健康接口 → 实际数据源**

## 2. 日志检索、AdaPay 报文与 dev 临时调级

### 限量检索当前及轮转日志

先列出目标目录文件名与修改时间，确认覆盖请求时间段及主机/容器/日志时区（未核实前不直接换算时区），再限量检索匹配行与上下文：

```bash
# 在 workspace 根目录运行；仅传递日志路径和本次检索条件
ssh "${SSH_ARGS[@]}" "$DEPLOY_USER@$SERVER_HOST" bash -s -- \
  "${YSHOP_SERVER_LOG_FILE:?先确认应用日志路径}" \
  "${YSHOP_ACCESS_LOG_FILE:?先确认访问日志路径}" \
  '2026-10-15 22:02:24' '/admin-api/example/path' <<'REMOTE'
server_log=$1 access_log=$2 time_match=$3 path_match=$4

search_file() {
  case "$1" in
    *.gz) zgrep -n -F -C 8 -- "$2" "$1" || true ;;
    *)    grep  -n -F -C 8 -- "$2" "$1" || true ;;
  esac
}

search_file "$server_log" "$time_match"
for file in "${server_log%/*}"/server.*.gz; do
  [[ -f "$file" ]] && search_file "$file" "$time_match"
done
search_file "$access_log" "$path_match"
for file in "${access_log%/*}"/access.*.gz; do
  [[ -f "$file" ]] && search_file "$file" "$path_match"
done
REMOTE
```

### AdaPay 外部请求与响应报文

确认运行实例与请求时间后，在应用标准输出日志（`${YSHOP_ACCESS_STD_OUT}`，容器环境同时核对 `docker logs`）中按时间和业务标识检索 AdaPay 的请求与响应报文。

### dev 单 logger 临时调级（仅限 dev）

无需重启，在目标 dev 实例本机通过 Actuator 调整（当前可能匿名开放，勿经公网调用；逐实例生效，重启失效）：

```bash
logger_name='co.yixiang.yshop.module.example.ExampleService'
curl -X POST "http://127.0.0.1:8888/actuator/loggers/${logger_name}" \
  -H 'Content-Type: application/json' -d '{"configuredLevel":"DEBUG"}'

# 排查结束后立即恢复继承级别
curl -X POST "http://127.0.0.1:8888/actuator/loggers/${logger_name}" \
  -H 'Content-Type: application/json' -d '{"configuredLevel":null}'
```

## 3. 核对运行实例与版本

本地分支或未提交文件不能代表运行制品身份。优先锁定运行版本 commit，再对照该 commit 代码分析堆栈或业务口径：

| 对象 | 核对要点 |
|---|---|
| 运行实例 | 识别 systemd、Docker 或裸进程；核查状态、PID、启动参数与监听端口 |
| 制品与配置 | 定位实际 JAR 或镜像；记录 SHA-256、内嵌 commit、JDK、Spring profile，以及外置配置/启动参数覆盖关系 |
| 代码对照 | 切换到运行制品对应的 commit，沿 `Controller → Service → Mapper/外部依赖` 还原校验、状态定义与筛选条件 |

## 4. 只读查询数据库（故障核对与运营统计）

先确认目标环境与实际数据源（`prod.env` 中的 `DB_HOST` 是供本地受控运维使用的外网 RDS 地址，生产容器可能连内网地址；勿以 dev 配置代替 prod）。数据库账号本身应具备只读权限，不只依赖事务保护。

首次使用且 `.venv` 不存在时初始化依赖：

```bash
python3 -m venv .agents/skills/devops-diagnostics-query/.venv
.agents/skills/devops-diagnostics-query/.venv/bin/pip install \
  -r .agents/skills/devops-diagnostics-query/requirements.txt
```

按 §1 加载目标环境后，通过标准输入向脚本传入参数化单条 `SELECT` 或只读 `WITH ... SELECT`（CTE）JSON（自动在只读事务中执行，最多返回 200 行并标记 `truncated`）：

```bash
# 明细核对示例（限定租户、主键、逻辑删除与 LIMIT）
.agents/skills/devops-diagnostics-query/.venv/bin/python \
  .agents/skills/devops-diagnostics-query/scripts/query-readonly-db.py <<'JSON'
{"sql":"SELECT id, tenant_id, status FROM example_table WHERE tenant_id=%s AND id=%s AND deleted=0 LIMIT 50","params":[158,123]}
JSON

# 运营聚合/CTE 统计示例（优先聚合，明确时间范围与时区口径）
.agents/skills/devops-diagnostics-query/.venv/bin/python \
  .agents/skills/devops-diagnostics-query/scripts/query-readonly-db.py <<'JSON'
{"sql":"WITH scoped AS (SELECT status, amount FROM example_orders WHERE tenant_id=%s AND deleted=0 AND create_time >= %s AND create_time < %s) SELECT status, COUNT(*) AS cnt, COALESCE(SUM(amount), 0) AS total_amount FROM scoped GROUP BY status ORDER BY status","params":[158,"2026-11-01 00:00:00","2026-12-01 00:00:00"]}
JSON
```

运营查数注意：优先在 SQL 中完成聚合（`COUNT`/`SUM`/`GROUP BY`）；若明细确需超过 200 行，按时间区间或主键游标分批查询并注明 `truncated` 状态。查询失败时仅记录异常类型与 SQLState，再排查网络与授权，不打印连接配置或驱动敏感详情。

## 5. 根因判定与 Arthas 观测

### Phoenix LLM 调用链

通过 Phoenix MCP 只读查询，先按 session ID 调 `getSession` 取得 trace IDs；没有 session ID 时用 `listProjectTraces` 按项目、时间范围或 session 筛选，再用 `getSpans` 按 trace ID 取完整 spans。按父子关系检查 LLM 与 tool span 的输入、输出、状态和耗时，和应用/网关日志按时间（报告统一用 `Asia/Shanghai`）交叉核对。项目名为 `yshop-agent-service-dev` 或 `yshop-agent-service-prod`，以实际 profile 为准。

Phoenix MCP endpoint 为 `https://phoenix.holuntech.cn/mcp`，Bearer token 由 `PHOENIX_API_KEY` 提供。该变量来自 Codex MCP 运行环境，不由 `load_ops_env` 管理；不得打印、复制到命令行或报告。未连 MCP 时可在 Phoenix UI 按同一项目、session/trace 和时间范围只读查询。

### 根因核对方法

- 同时检查 HTTP 状态、业务码/消息、应用异常和副作用证据；不因 HTTP 200 误判成功，也不凭通用错误文案下结论。
- 沿堆栈确认最后一条成功步骤、紧随其后的失败位置及后续步骤是否执行，再用同一租户和主键核对数据与同版本代码。
- 外部系统故障核对三段证据：**业务筛选结果 → 外发目标数组 → 外部响应**。
- 结论分级：**已证实**（日志、数据与运行版本代码互证）、**待验证**（缺远端版本/数据/外部响应支撑）、**无证据**（未查到不等于“未发生”）。

### Arthas 短时观测（日志不足时按需使用）

仅用于只读观测，禁止 `redefine`、热更新、重启或变更运行状态。确认容器、运行版本和 Java 进程 UID/GID 后启动（以下假设 UID/GID 为 `10001:10001`，不同则替换）：

```bash
container_name=your-container
docker exec -it --user 10001:10001 "$container_name" \
  java -jar /opt/arthas/arthas-boot.jar
```

定位实际类和方法后限次采集（不使用大范围通配符；同名类存在多 ClassLoader 时先用 `sc -d` 查 hash，再加 `-c <hash>`）：

```text
sc -d com.example.TargetService
sm com.example.TargetService targetMethod
watch com.example.TargetService targetMethod '{params,returnObj,throwExp}' -x 2 -n 5
trace com.example.TargetService targetMethod '#cost > 100' -n 5
stack com.example.TargetService targetMethod -n 5
```

排查结束后必须执行 `reset` 恢复被增强的类，再执行 `stop` 关闭服务端，并在移交记录中注明实例、类/方法、采集条件、时间范围和结论。若 Arthas 不可用或无法 attach，记录限制直接移交，不通过修改线上启动参数绕过。
