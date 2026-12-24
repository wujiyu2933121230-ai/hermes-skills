# UFW 防火墙管理（Hermes machines 执行版）

用户说「给某台 VPS 开个端口 / 看下防火墙 / 封个 IP / 开启或关闭防火墙」时，由 agent 通过 Hermes machines 的 `device="<machine-id>"` 在目标机上执行并回报。

## When to Use

- 查看 / 新增 / 删除 UFW 规则、放行端口（单个或范围）
- 拉黑 / 放行某个 IP
- 安装、开启、关闭 UFW

不适用：已在用自定义 iptables/nftables 规则的机器（先确认，别直接装 UFW；若是 UFW + 原生 nftables 双防火墙，按下方“多防火墙叠加”一节收敛）。本 skill 不负责修改 SSH 端口。

## 目标机器

目标机器用 Hermes 上下文 Connected machines 里的 device id 指定；所有命令通过 `terminal(command=..., device="<machine-id>")` 执行。用户没指定机器先问，不要猜；机器未登记/未 allow 时让用户运行 `hermes machines list` / `hermes machines allow <name>`。所有改动前先只读查看当前状态。

## 先看现状（必做）

```bash
ufw status verbose 2>&1 || echo 'ufw 未安装'
ufw status numbered 2>&1 || true
sshd -T 2>/dev/null | awk 'tolower($1)=="port"{print "ssh_port=" $2}'
```

如果机器上已有手写的 iptables / nftables 规则：

```bash
iptables -S 2>/dev/null | head -30
nft list ruleset 2>/dev/null | head -30
```

这类机器**不要直接 `ufw enable`**（两套规则会叠加），先向用户说明并确认。

## 多防火墙叠加：检测与统一到 UFW（实测）

UFW 在 nftables 后端下通常只生成 `ip filter` / `ip6 filter` 表；如果 `nft list tables` 里还有 `inet filter` 等其他原生表，说明存在**独立于 UFW 的另一层防火墙**。原生 `table inet filter` 若有 `hook input ... policy drop` 且只显式放行旧端口，会先于或独立于 UFW 丢弃新端口包——此时 `ufw allow <新端口>` 看似成功，外部仍然连不上。

### 检测（每次巡检/改规则前）

```bash
systemctl is-active ufw nftables firewalld 2>/dev/null
systemctl is-enabled ufw nftables firewalld 2>/dev/null
nft list tables 2>/dev/null
nft list ruleset 2>/dev/null | head -120
ufw status verbose 2>/dev/null
```

判定：
- `table ip filter` / `table ip6 filter`：UFW 或 iptables-nft 管理，正常
- 额外出现 `table inet filter`、自定义 `table ip ...` 等，且含 `hook input ... policy drop` → **重点检查是否只放行旧 SSH/业务端口**
- `nftables.service` enabled 且 `/etc/nftables.conf` 存在自定义 input drop 链 → 改规则前必须同步处理，不能只改 UFW

### 统一收敛到 UFW 的安全步骤

适用于“已有 UFW，但还有一套简单原生 nftables input drop 链”的机器（例如只放行 SSH 和单一业务端口）：

1. 备份原配置并确认 UFW 规则完整（IPv4 + IPv6）：
   ```bash
   cp -a /etc/nftables.conf /root/nftables.conf.ufw-migration-$(date +%Y%m%d-%H%M%S)
   ufw status verbose
   ```
   确认 UFW 已放行 SSH 端口、所有业务端口；默认 `deny incoming` / `allow outgoing`，`IPV6=yes`。
2. **不要直接 `systemctl stop nftables`**：其 `ExecStop=/usr/sbin/nft flush ruleset` 会把 UFW 的表一起清掉。先只删除自定义原生表：
   ```bash
   nft list tables
   nft delete table inet filter   # 换成实际自定义表名；不要删 ip/ip6 filter
   ```
3. 禁止开机加载 nftables 配置：
   ```bash
   systemctl disable nftables.service
   systemctl mask nftables.service
   mv /etc/nftables.conf /etc/nftables.conf.disabled
   ```
   保留 `/root/nftables.conf.ufw-migration-*` 备份，必要时可回滚。
4. 重载 UFW 并复核：
   ```bash
   ufw reload
   nft list tables          # 期望只剩 table ip filter / table ip6 filter
   ufw status verbose
   systemctl is-enabled nftables.service   # 期望 masked
   systemctl is-active nftables.service    # 重启后应为 inactive
   ss -ltnp | grep sshd
   ```
5. 本机与外部同时验证 SSH 端口、业务端口可达，然后重启一次确认 `nftables` 不会重新加载且 SSH/业务仍可连；重启前必须征得用户同意。
6. 若需要保留 nftables 为主防火墙，则不要做本节收敛，改走 `nftables.conf` 维护并同步更新 UFW，保持与其余机器管理策略一致即可。

## 安装

```bash
apt-get update -qq && apt-get install -y ufw
```

## 常用操作

| 操作 | 命令 |
| --- | --- |
| 查看规则 | `ufw status verbose` / `ufw status numbered` |
| 放行端口 | `ufw allow 80/tcp`、`ufw allow 8000:8010/tcp`、`ufw allow 443/udp`（不写协议则 tcp+udp 都放行） |
| 按编号删除 | `ufw delete <编号>`（会提示确认，非交互可加 `--force`） |
| 拉黑 IP | `ufw deny from 203.0.113.66` |
| 放行 IP | `ufw allow from 203.0.113.66` |
| 开启 | `ufw --force enable` |
| 关闭 | `ufw disable` |
| 恢复默认策略 | `ufw default deny incoming && ufw default allow outgoing` |

- 批量改动前备份：`cp -a /etc/ufw /root/ufw-backup-$(date +%F-%H%M%S)`
- UFW 的编号规则里 IPv4 和 IPv6 是两条；删端口时记得核对两条是否都已删除。

## 开启防火墙的安全流程（防失联）

1. 先查出当前 SSH 端口：`SSH_PORT=$(sshd -T | awk 'tolower($1)=="port"{print $2}')`
2. **先放行 SSH 端口**：`ufw allow "${SSH_PORT}/tcp"`
3. 如需额外业务端口再单独放行。
4. 再开启：`ufw --force enable`
5. **复验连接仍在**：用 `hermes machines test <name>`（或从另一台机器）确认全新连接仍可登录；不要只依赖当前 Hermes 会话的复用连接。
6. 报结果时给出 `ufw status verbose` 和当前 SSH 端口。

## 验证

- 每次变更后：`ufw status numbered` 核对规则确实存在/消失
- 开启后：新连接成功；需要时从外部测目标端口（`nc -vz` 或更强）
- 关闭后：`ufw status` 应为 `Status: inactive`

## 常见坑

- 没先放行 SSH 端口就 enable → 把自己关在外面，只能进商家控制台救。
- 已有自定义 iptables/nftables 的机器不要硬开 UFW。
- **UFW active 不等于规则生效**：若同时存在原生 nftables input drop 链，只放行 UFW 不够；按“多防火墙叠加”一节先检查 `nft list tables` / `nft list ruleset`，必要时统一到 UFW。
- 删除编号前先 `ufw status numbered` 看清编号，别闭眼删 1。
