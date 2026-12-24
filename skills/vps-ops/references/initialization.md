# 已登记 VPS 配置初始化流程（Hermes machines 执行版）

用户不需要自己执行命令。用户说「把某台已登记的机器按标准配置好 / 补齐初始化」时，由 agent 通过 Hermes machines 的 `device="<machine-id>"` 按固定顺序完成并逐项验收。

## When to Use

- 已经在 Hermes machines 中登记并 `allow` 的 Debian / Ubuntu 机器，需要按统一标准补齐系统配置
- 换机或重装后重新登记到 Hermes machines 的机器；老机也可按同一清单补齐（先在只读预检里分辨哪些已经生效，已生效的步骤跳过，不要重做）

不适用：新机首次接入、密钥下发、SSH 端口/lock、跳板机都在本 skill 范围外，必须先在 Hermes machines 完成登记；业务站点/容器部署由对应业务 skill 处理。

## 开始前一次问清（不要边做边问）

- 目标机器的 device id（只从 Connected machines 里选，不猜）
- 是否开 UFW（默认开，只放行 SSH）
- 是否用固定 DNS（默认混合策略）、是否关闭 IPv6（默认不动）
- 是否建 Swap（默认按内存大小建，可跳过）、是否开 BBR（默认推荐海外机开）
- 是否有业务依赖 IPv6，或当前连接是否走 IPv6

## 固定顺序

| 步骤 | 动作 | 验收 | 参考 |
| --- | --- | --- | --- |
| 1 | 只读预检（不改任何东西） | 已记录系统/内存/磁盘/防火墙/IPv6/SSH 端口现状 | 本文件 |
| 2 | 安装远端基础工具 | 验收命令无 `missing:` 行；`apt-get` 无报错 | 本文件 |
| 3 | UFW 放行 SSH 并开启 | `ufw status verbose` 含 SSH 端口，连接仍正常 | `references/ufw-firewall.md` |
| 4 | DNS（+ 可选 IPv6 / 地址优先） | `getent hosts deb.debian.org` 能解析，`/etc/resolv.conf` 符合策略 | `references/vps-dns-ipv6.md` |
| 5 | 时区北京时间 + NTP 同步 | `timedatectl`：Asia/Shanghai、synchronized yes、NTP active | `references/vps-time-swap.md` |
| 6 | Swap（默认建，可跳过） | `swapon --show` 有 `/swapfile`、`free -m` 可见、fstab 只有一条 | `references/vps-time-swap.md` |
| 7 | BBR（可选，推荐） | `bbr-tune.sh check` 返回 0、`ss -ti` 新连接出现 bbr | `references/bbr-tuning.md` |
| 7b | initcwnd 32（默认开启，与 BBR 配套） | `initcwnd-tune.sh check` 返回 0、v4/v6 默认路由带 `initcwnd 32 initrwnd 32`、单元 enabled | 本文件 |
| 8 | 收尾验收与回报 | 下方清单逐项真实回读 | — |

> 所有步骤的命令都在目标机器执行：Hermes 用 `terminal(command=..., device="<machine-id>")`；读配置用 `read_file(..., device=...)`。

## 1. 只读预检（不改任何东西）

```bash
hostname; grep -E "^(PRETTY_NAME|VERSION_ID)=" /etc/os-release
systemd-detect-virt; findmnt -n -o SOURCE /; free -m; df -m /
ip -6 route show default; timedatectl show -p Timezone --value
sshd -T | grep -Ei "^(port|passwordauthentication|permitrootlogin|pubkeyauthentication) "
ufw status verbose 2>&1 || true; command -v ufw || echo ufw-not-installed
systemctl is-enabled ufw nftables firewalld 2>/dev/null || true
iptables -S 2>/dev/null | head -20; nft list tables 2>/dev/null; nft list ruleset 2>/dev/null | head -60
```

- 虚拟化/容器环境（`systemd-detect-virt` 返回非 `none` 的容器类型）先停下回报：端口、防火墙、BBR 在容器里行为不同。
- 已有自定义 iptables/nftables 规则不要直接开 UFW，先按 `references/ufw-firewall.md` 向用户说明。
- **检查防火墙是否多层叠加**：`nft list tables` 若除 `ip filter` / `ip6 filter` 外还有 `inet filter` 等原生表，且含 `hook input ... policy drop`，说明存在独立于 UFW 的防火墙层；必须确认 SSH/业务端口在该层也放行，或按 `references/ufw-firewall.md` 统一收敛到 UFW。
- 记下当前 SSH 端口与 `sshd -T` 实际值（含 `permitrootlogin` 现值），后续每一步都以实读为准，不靠猜。非 root 用户先停下确认，后续命令按 root 执行。

## 2. 安装远端基础工具

```bash
apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl wget gnupg git python3 python3-pip python3-venv unzip zip jq nano htop tmux dnsutils lsof rsync mtr-tiny traceroute tree ncdu ufw && apt-get clean
for c in git curl wget gpg python3 pip3 unzip zip jq nano htop tmux dig lsof rsync mtr traceroute tree ncdu ufw; do command -v "$c" >/dev/null || echo "missing: $c"; done; echo tools-check-done
```

- 安装内容：`git`、`python3`（含 `pip`、`venv`）、`curl`/`wget`/`ca-certificates`、`gnupg`、压缩工具、`jq`、编辑器 `nano`，以及 `htop`/`tmux`/`dnsutils`/`lsof`/`rsync`/`mtr-tiny`/`traceroute`/`tree`/`ncdu` 等诊断工具；`ufw` 也在这里一次装好。
- 最小化 Debian/Ubuntu 镜像常缺这些包；安装前确认根分区可用空间 ≥ 300MB（实测最小 Debian 装完并清缓存约 230MB）；空间不足先问用户，不要硬装。
- 若 `apt-get update` 解析失败，先按 `references/vps-dns-ipv6.md` 检查 `/etc/resolv.conf`。
- `chrony` 不放进本步骤安装列表（会与 `systemd-timesyncd` 冲突），按步骤 5 的条件安装。
- 验收：上面命令无 `missing:` 输出（只看到 `tools-check-done`）；`apt-get` 无报错。若预检发现自定义 iptables/nftables，仍按 `references/ufw-firewall.md` 确认后再启用 UFW。

## 3. 防火墙（UFW）

```bash
SSH_PORT=$(sshd -T | awk 'tolower($1)=="port"{print $2}')
ufw allow "${SSH_PORT}/tcp" && ufw --force enable && ufw status verbose
```

- `ufw` 已在步骤 2 安装；若跳过该步，先 `command -v ufw >/dev/null || (apt-get update -qq && apt-get install -y ufw)`。
- 严格先放行 SSH 端口再 `enable`；只有明确需要才额外放行业务端口，不预开无关端口。
- 已有手写 iptables/nftables 的机器别直接开，先回报。
- **UFW 验收还要确认没有另一层防火墙抢先生效**：
  ```bash
  nft list tables 2>/dev/null           # 期望只看到 table ip filter / table ip6 filter
  systemctl is-enabled nftables.service 2>/dev/null || true   # 期望 masked/disabled；若要用 nftables 则需逐项对齐端口
  ```
  若存在原生 `inet filter` / 自定义 input drop 链，按 `references/ufw-firewall.md` 统一到 UFW 或同步放行端口，不能只信 `ufw status`。
- 验收：`ufw status verbose` 里 SSH 端口是 ALLOW；开启后立即用 `hermes machines test <name>` 或新的独立连接复验仍可登录（不要只看复用连接）；`failed` 为 0。

## 4. DNS / IPv6 / 地址优先

- 按 `references/vps-dns-ipv6.md` 写 `/etc/resolv.conf`：固定的主 Cloudflare `1.1.1.1`、备 Google `8.8.8.8`；仅当 `ip -6 route show default` 有输出时才追加 v6 上游。写前留备份，写后 `getent hosts deb.debian.org` 必须成功，否则立即恢复。
- IPv6 默认不动；用户明确要求关闭且当前 SSH/业务不依赖 v6 时，才按参考文档关闭。地址优先（`/etc/gai.conf`）只在用户明确要求时改。

## 5. 时区与时间

```bash
timedatectl set-timezone Asia/Shanghai && timedatectl set-ntp true
```

- 没有 chrony/systemd-timesyncd 的机器按 `references/vps-time-swap.md` 安装 chrony 并同步（chrony 故意未放进步骤 2，避免与 systemd-timesyncd 冲突）。
- 验收：`timedatectl` 显示 `Time zone: Asia/Shanghai (CST, +0800)`、`System clock synchronized: yes`、`NTP service: active`。

## 6. Swap（默认建；用户拒绝或磁盘不足则跳过）

- 大小按预检内存：≤1G → 1G；1–2G → 2G；>2G → 4G；磁盘可用空间不足「大小 + 256MB」就不建。
- 按 `references/vps-time-swap.md` 创建 `/swapfile`（权限 600）、fstab 只留一条；swappiness 设 10–30（常用 10）。
- 验收：`swapon --show` 出现 `/swapfile` 且大小正确、`free -m` 的 Swap 非 0、`grep -c '^/swapfile ' /etc/fstab` 为 1。

## 7. BBR（可选，海外机推荐）

按 SKILL.md 脚本约定，把 `scripts/bbr-tune.sh` 写到目标机 `/tmp/bbr-tune.sh`：

```bash
bash /tmp/bbr-tune.sh status
bash /tmp/bbr-tune.sh apply
bash /tmp/bbr-tune.sh check
```

- 先 `status` 给用户看现状再 `apply`；不换内核、不上 BBRv3。
- `default_qdisc = fq` 只对之后新建网卡生效，当前网卡重启后才是 fq；不要手工 `tc qdisc replace`（会顶掉限速规则）。
- 验收：`check` 返回 0；`ss -ti | grep -m3 bbr` 在新建连接里出现 bbr。

## 7b. initcwnd 32（默认开启）

按 SKILL.md 脚本约定，把 `scripts/initcwnd-tune.sh` 写到目标机 `/tmp/initcwnd-tune.sh`：

```bash
bash /tmp/initcwnd-tune.sh apply
bash /tmp/initcwnd-tune.sh check
```

- 给 IPv4 / IPv6 默认路由设 `initcwnd 32 initrwnd 32`（默认 10 包 → 32 包，约 48KB），只加速新建连接的起步（高 RTT 线路每连接省约 1 个 RTT），不影响吞吐/重传；由 `initcwnd-tune.service`（oneshot）开机重放；`apply` 会把脚本自身安装到 `/usr/local/sbin/initcwnd-tune.sh`。
- 不改 qdisc/sysctl，不与 BBR/限速冲突；`initcwnd-tune.sh revert` 可撤（撤后 `ip -4/-6 route show default` 应不再带 `initcwnd/initrwnd`，再跑 `check` 返回非 0 / MISMATCH，单元已移除）。
- 老机补齐同样适用（先只读 `status`；已有 32 的跳过）。
- 验收：`check` 返回 0；`ip -4 route show default` 与 `ip -6 route show default`（有 v6 时）都带 `initcwnd 32 initrwnd 32`；`systemctl is-enabled initcwnd-tune.service` 为 enabled。

## 8. 收尾验收与回报（逐项真实回读，不许只凭命令退出码）

```bash
sshd -T | grep -Ei "^(port|passwordauthentication|kbdinteractiveauthentication|permitrootlogin|pubkeyauthentication) "
ufw status verbose; nft list tables 2>/dev/null; systemctl is-enabled nftables 2>/dev/null || true
cat /etc/resolv.conf; timedatectl; swapon --show; free -m
```

回报必须写清：

- 系统版本与内核；目标机器 device id、当前 SSH 端口、登录方式
- 基础工具安装结果（远端是否无 `missing:` 输出）
- UFW 是否开启、放行了哪些端口；`nft list tables` 是否只剩 UFW 的表、`nftables.service` 是否 masked/disabled（或说明为何保留 nftables 并已同步放行）
- DNS 写入内容与解析验证；IPv6 开关/地址优先状态（没改也写明没动）
- 时区与同步状态、Swap 大小与 swappiness
- BBR 是否开启及 `check` 结果；initcwnd 32 是否生效：`initcwnd-tune.sh check` 返回 0、v4/v6 默认路由带 `initcwnd 32 initrwnd 32`、`initcwnd-tune.service` enabled
- 未做/待用户确认项（安全组、后续业务部署等）

## 老机补齐注意事项（实测）

- 先只读预检，已生效的步骤直接跳过：防火墙、时区、swap 通常已达标，不要为了「按流程」重做（老机可能还跑着 iptables + fail2ban，硬开 UFW 有断网风险）。
- `/etc/nsswitch.conf` 的 hosts 行含 `resolve` 且 systemd-resolved 在跑时，只按 DNS 一节写 `/etc/resolv.conf` 不会改变解析路径（glibc 走 nss-resolve）；要同步把 `/etc/systemd/resolved.conf` 的 `DNS=` 改成同一组上游并关 `DNSOverTLS`，或去掉 `resolve` 改用 `dns`。
- 老机器常见旧调优残留：`net-tune-persist` / `bbr-optimize-persist` / `dns-purify-persist` / `initcwnd` / `cpa-sk5-whitelist` / `net-tcp-boot-watch(.timer)` 与 `zzz-bbr-ultimate.conf` / `zzz-local.conf` / `zzz-reserved-ports.conf` / `99-tfo.conf`。先 tar 备份再删；删完 `bbr-tune.sh apply`，`/etc/sysctl.d/` 只留 `zzz-vps-net.conf`。
- 旧 `.bashrc` 可能仍 source 已删除的 `~/.acme.sh/acme.sh.env`，每次登录都报错；删掉该行。
- **GCP 实例自定义 hostname 会被覆盖**：`hostnamectl set-hostname` 之外还要停用/覆盖 `/etc/dhcp/dhclient-exit-hooks.d/google_set_hostname` 与 `/usr/lib/networkd-dispatcher/{configured.d,routable.d}/google_hostname.sh`（可在 `/etc/networkd-dispatcher/...` 放同名 no-op 脚本覆盖），同步整理 `/etc/hosts`，最后重启验证；否则重启后会被 metadata hostname 改回 `instance-...`。
- **apt purge 不要用 `linux-image-6.1*` 这类通配符**：apt 会把 `6.1*` 匹配到 `6.12.x`，可能误删备用/正在运行的内核。清理旧内核时按 `dpkg -l 'linux-image*'` 列出完整包名后精确点名 purge。

## 严禁事项

- 不清盘重装系统、不换内核：清盘不可恢复，换内核可能开不了机且没有现场救援。
- 没先放行 SSH 端口就 `ufw --force enable`：会立刻 SSH 失联，只能去商家面板救。
- 跳过只读预检直接改配置；跳过用户确认直接开 UFW、关闭 IPv6 或重启：可能改错机器或断掉正在使用的连接。
- 把密码、私钥内容写进命令行参数、日志或聊天正文：会留在进程列表、shell 历史和会话记录里造成泄露。
- 用复用连接当防火墙/网络改动后的唯一复验依据：ControlMaster 会跳过重新认证，给出假阳性。
