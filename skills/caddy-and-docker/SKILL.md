---
name: caddy-and-docker
description: "Caddy 站点与 Docker/Compose 容器运维：安装修复、反向代理、静态站、证书排查、容器日志/健康/端口/网络排查、镜像预检和磁盘清理。通过 Hermes machines 的 device 参数在目标机器上执行，不直接使用 ssh。Use when asked to manage Caddy or Docker on a registered Hermes machine. 触发词：Caddy、Caddyfile、反代、反向代理、静态网站、HTTPS、证书、Docker、Compose、容器、站点、端口映射、容器网络、docker logs、容器清理。"
license: MIT
compatibility: "Hermes Agent with a saved SSH machine enabled for agent tools (hermes machines add / allow). Remote host: Debian/Ubuntu with systemd; Caddy and Docker are installed or repaired on demand. No direct ssh/ssh-vps.config/ssh-vps.sh usage: all remote calls go through the terminal/read_file/write_file/patch/search_files device parameter."
metadata:
  author: caddy-and-docker contributors
  version: "1.0.0"
  hermes:
    tags: [caddy, docker, compose, vps, devops, container, reverse-proxy]
---
# Caddy and Docker

在已登记的 Hermes 机器上做 Caddy 站点运维与 Docker/Compose 容器运维。覆盖安装/修复、日常操作、排障、验证和清理；不负责 VPS 开荒、SSH 加固、改端口、UFW、DNS、Swap、BBR。

## 目标机器与执行方式

- 目标机器 id 取自 Hermes 上下文中的 Connected machines（只包含 `agentExec` 已开启的机器）。
- 所有远程操作必须在对应工具调用里传 `device="<machine-id>"`：
  - 执行命令：`terminal(command="...", device="<machine-id>")`
  - 读文件：`read_file(path="/etc/caddy/Caddyfile", device="<machine-id>")`
  - 改文件：`patch(...)` / `write_file(...)` 同样传 `device="<machine-id>"`
  - 搜索：`search_files(..., device="<machine-id>")`
- 用户没指定机器时先问清楚，不要自行猜 device id。
- 机器不在列表里时，让用户运行 `hermes machines list` 和 `hermes machines allow <name>`；不要用普通 ssh、`~/.ssh/vps.config`、`ssh-vps.sh` 绕过 Hermes machines。
- 远程命令每次都可能在新 shell 中执行：用绝对路径，不依赖 `cd` 或上一条命令的临时变量；不要跑交互式命令（`docker exec -it` 改为非交互的 `docker exec`）。
- `scripts/image-facts.py` 只访问镜像 registry，不访问目标机，属于 Hermes 本机脚本，用默认 `device="agent"` 运行即可。

## 子模块参考

| 场景 | 参考文档 |
| --- | --- |
| Caddy 安装/更新、站点、反代、证书、故障排查 | `references/caddy.md` |
| Docker/Compose 安装修复、日常操作、健康/端口/网络/DNAT 排查、镜像预检、磁盘清理 | `references/docker.md` |

## 安全修改协议

修改远端配置前必须先备份、后校验、再重载；校验失败立即恢复备份，不重载：

1. 用 `read_file` 读当前配置（Caddyfile 或 compose 文件）。
2. `terminal` 在目标机备份：`cp -a <file> <file>.bak.$(date +%Y%m%d-%H%M%S)`。
3. 用 `patch`（小改动）或 `write_file`（整文件）修改；不要在远端用 `sed` 拼接无校验覆写。
4. 校验：
   - Caddyfile：`caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile`
   - Compose：`docker compose -f <file> config -q`
5. 校验通过后再 `systemctl reload caddy` 或 `docker compose -f <file> up -d`。
6. 验证服务状态和实际访问结果；失败用备份恢复。

安全底线：

- **日志必须有上限**：`docker logs --tail 50 ...`，严禁无 `--tail` 全量输出撑爆上下文。
- **破坏性清理需用户确认**：`docker system prune`、`docker system prune -a`、`docker volume prune`、`docker network rm`、删除站点、停止服务前先说明影响并得到同意；尤其禁止未经确认执行 `docker system prune -a --volumes`。
- **发布端口默认只绑回环**：`-p 127.0.0.1:<hostport>:<containerport>`，对外统一由 Caddy 反代 + 鉴权接管。
- **改完必须验证**：不能只报“已修改”，要给出 `caddy validate`、`systemctl is-active`、`curl`、`docker ps`、`docker compose ps`、`docker logs --tail` 等实际证据。
- **权限范围**：machines 的 `allow/deny` 不是 OS 权限边界，操作只在用户指定的已授权机器上进行。

## 常见组合流程：Caddy 反代本机容器

1. 确认容器只发布到回环，且宿主端口未被占用：
   - `docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'`
   - `ss -ltnp | grep -E ':80|:443|<宿主机端口>'`
2. 校验上游：`curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:<宿主机端口>`
3. 备份 Caddyfile，添加反代块到 `127.0.0.1:<宿主机端口>`。
4. `caddy validate ...` 通过后 `systemctl reload caddy`。
5. 验收：`systemctl is-active caddy`、`curl -sSI https://<域名>`、容器 `docker ps` 正常。

## 收尾验收

- **Caddy**：`caddy validate` 通过；`systemctl is-active caddy` 为 `active`；`curl -sSI https://<域名>` 返回预期状态码；异常看 `journalctl -u caddy -n 50 --no-pager`。
- **Docker**：`docker ps` 状态 Up；`docker logs --tail 20 <name>` 无新错误；宿主侧 `curl 127.0.0.1:<port>` 或 `docker port` 验证可达；compose 栈 `docker compose ps` 全部 running/healthy；清理前后用 `docker system df` 对比。
