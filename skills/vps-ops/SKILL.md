---
name: vps-ops
description: "已登记 Hermes machines 的 VPS 日常运维：UFW 防火墙、DNS/IPv6、时区/时间同步、Swap、BBR/initcwnd、htb 限速、系统更新与磁盘清理、健康巡检、暴露面审计、延迟排查。全部通过 device 参数执行。Use when asked to inspect, tune, or maintain a registered VPS. 触发词：VPS 运维、巡检、防火墙、UFW、放行端口、DNS、IPv6、时间同步、Swap、BBR、initcwnd、限速、htb、口速、系统更新、清理磁盘、暴露面、时钟同步。"
license: MIT
compatibility: "Hermes Agent with a saved SSH machine enabled for agent tools (hermes machines allow). The machine must already be registered and reachable with key auth; this skill does not cover first-time onboarding, SSH key/port changes, or password login. Remote host: Debian/Ubuntu with systemd, root; scripts are uploaded through the device file tools and run on the target."
metadata:
  author: vps-ops contributors
  version: "1.0.0"
  hermes:
    tags: [vps, devops, server, ufw, dns, ipv6, swap, bbr, initcwnd, htb, maintenance]
---
# VPS Ops

在已经登记并放行的 Hermes machines 上做日常运维。覆盖 UFW、DNS/IPv6、时间与 Swap、BBR/initcwnd、限速、系统更新/磁盘清理、健康巡检、暴露面审计和延迟排查。

**不负责**：新机首次接入、密钥生成/下发、SSH 端口修改、关闭密码登录、跳板机、客户端私钥修复、文件 `pull/push`。这些必须由用户在 Hermes machines 之外完成；机器没登记时不要尝试用普通 ssh 绕过。

## 目标机器与执行方式

- 目标机器 id 取自 Hermes 上下文中的 Connected machines（只包含已开启 agent tools 的机器）。
- 所有远程操作必须在工具调用里传 `device="<machine-id>"`：
  - 命令：`terminal(command="...", device="<machine-id>")`
  - 读文件：`read_file(path="...", device="<machine-id>")`
  - 写/改文件：`write_file(...)` / `patch(...)` 同样带 `device="<machine-id>"`
  - 搜索：`search_files(..., device="<machine-id>")`
- 用户没指定机器时先问清楚，不要猜 device id。机器不在列表里时，让用户运行 `hermes machines list` / `hermes machines allow <name>`。
- 远程命令每次可能在新 shell 中执行：使用绝对路径，不依赖 `cd` 或上一条命令的临时变量；不要运行交互式命令。
- 多台机器可以并行发多个独立工具调用，不要用 `&` 后台。
- 本 skill 的 `references/` 里给出的命令默认都在目标机器执行（即通过带 `device` 的 `terminal`）。

## 脚本执行约定

`scripts/` 下的文件在 Hermes 执行机（skill 安装处），不在目标机上。需要运行目标机脚本时：

1. 读取本地脚本内容（本地 terminal 或 `read_file`）。
2. 用 `write_file(device="<machine-id>", path="/tmp/<name>.sh", content=...)` 写到目标机 `/tmp`，必要时 `chmod +x`。
3. `terminal(device="<machine-id>", command="bash /tmp/<name>.sh <args>")` 执行。
4. 若脚本自身会安装到 `/usr/local/sbin`（`initcwnd-tune.sh apply`、`net-limit.sh apply`）按其逻辑处理；其余临时脚本用完 `rm -f /tmp/<name>.sh`。

禁止用普通 `ssh` 直连执行这些脚本，所有操作必须走 Hermes machines 的 `device`。

## 子模块参考

| 场景 | 参考文档 | 配套脚本 |
| --- | --- | --- |
| 已登记机器的配置初始化顺序（预检 → 基础工具 → UFW → DNS → 时间 → Swap → BBR → initcwnd） | `references/initialization.md` | 见各步骤 |
| UFW 防火墙规则、多防火墙叠加 | `references/ufw-firewall.md` | — |
| DNS、IPv6 开关、地址优先 | `references/vps-dns-ipv6.md` | — |
| 时区、NTP、Swap、swappiness | `references/vps-time-swap.md` | — |
| BBR 调优 | `references/bbr-tuning.md` | `scripts/bbr-tune.sh` |
| 整机 htb 限速（可选，只建议优化线路） | `references/net-shaping.md` | `scripts/net-limit.sh`、`scripts/portspeed.sh` |
| 批量系统更新、磁盘清理、废弃服务下线 | `references/maintenance.md` | — |
| 主机状态快照与报错巡检 | `references/host-health-check.md` | `scripts/host-status-snapshot.sh` |
| 对外暴露面实测 | `references/exposure-audit.md` | — |
| 时钟同步故障与 NTS 兜底 | `references/clock-sync.md` | — |
| HTTPS 延迟与边缘节点判定 | `references/endpoint-latency.md` | — |

## 安全底线

- 改动前先只读查看；配置修改前先备份（`cp -a <file> <file>.bak.$(date +%Y%m%d-%H%M%S)`），再改、校验、生效。
- 高风险操作前先告知并征得用户同意：开启/关闭 UFW、关闭 IPv6、重启网络或系统、重启 sshd、清理磁盘、删除旧内核。
- **防失联**：开启 UFW 前先 `ufw allow <当前SSH端口>/tcp`；修改会断连的配置后，不要只依赖现有 Hermes 连接的 ControlMaster 复用做复验，用 `hermes machines test <name>`（或让用户从外部测试）确认仍可连接。
- 日志与输出必须有上限：`journalctl ... | tail -60`，不要无上限倾倒日志。
- 涉及磁盘清理时，数据库转储/备份文件未取回并校验前绝不删除。
- 报结果必须给真实回读证据；不要只凭命令退出码宣称生效。

## 收尾验收速查

- **initcwnd 32**：`initcwnd-tune.sh check` 返回 0；`ip -4 route show default`（有 IPv6 再 `ip -6 route show default`）带 `initcwnd 32 initrwnd 32`；`systemctl is-enabled initcwnd-tune.service` 为 `enabled`。
- **BBR**：`bbr-tune.sh check` 返回 0；`ss -ti | grep -m3 bbr` 在新建连接中出现 bbr。
- **UFW**：`ufw status verbose` 含 SSH 端口 ALLOW；`nft list tables` 只剩 `ip filter` / `ip6 filter`（或说明为何保留其他防火墙并已同步放行）；`hermes machines test <name>` 成功。
- **net-limit.sh**：持久化靠 `/var/lib/net-limit/state` + `net-limit.service`；`remove` 恢复 root `fq` 并清理 ingress/ifb；无 state（或 root 已不是本脚本 `htb 1:`）时拒绝拆除，`--force --iface <网卡>` 才强制。

## 验证

- 校验 skill 结构与 frontmatter：`python3 scripts/validate-skill.py`
