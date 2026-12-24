#!/usr/bin/env bash
# host-status-snapshot.sh — 单机状态快照（只读，无副作用）
# 用法（在目标机上执行，由 Hermes machines device 上传后运行）：
#   bash /tmp/host-status-snapshot.sh [要核证书的域名 ...]
# 采集内容：身份/CPU/负载内存磁盘/失败单元/关键单元/监听端口/高内存进程/TLS 到期。
# 不采集对外可达性——那必须从另一台机器测（见 references/host-health-check.md）。
# 只做读取，不含任何会改变状态的动词，可直接在生产机上跑。
set -u

hr() { printf '\n=== %s ===\n' "$1"; }

hr identity
hostnamectl 2>/dev/null | sed -n '1,8p'
printf 'time : %s (%s)\n' "$(date '+%F %T %Z')" "$(timedatectl show -p Timezone --value 2>/dev/null)"
printf 'virt : %s\n' "$(systemd-detect-virt 2>/dev/null || echo none)"

hr cpu
lscpu | grep -E '^(Architecture|Vendor ID|Model name|CPU\(s\)|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\)|L2 cache|L3 cache|Virtualization|Hypervisor vendor)' || true
echo 'note: 虚拟机上 Model name 与 socket 计数是 QEMU 上报的呈现，不等于宿主真实 CPU/物理路数'

hr 'load / memory / disk'
uptime
free -h
df -h / | tail -1

hr 'failed units'
systemctl --failed --no-legend --no-pager 2>/dev/null || true

hr 'key units'
for u in ssh sshd nginx chrony cron cronie rsyslog systemd-journald systemd-timesyncd; do
  s=$(systemctl show -p ActiveState --value "$u" 2>/dev/null)
  e=$(systemctl show -p UnitFileState --value "$u" 2>/dev/null)
  [ -n "$s" ] && printf '%-20s active=%-10s unit=%-8s\n' "$u" "$s" "${e:-?}"
done

hr listeners
ss -ltnp 2>/dev/null | awk 'NR==1 || /LISTEN/' | head -40

hr 'top rss'
ps -eo pid,comm,rss --sort=-rss 2>/dev/null | head -6

hr tls
if [ "$#" -eq 0 ]; then
  echo '未指定域名，跳过（调用时追加域名）'
else
  for d in "$@"; do
    printf '%s -> ' "$d"
    echo | openssl s_client -connect 127.0.0.1:443 -servername "$d" 2>/dev/null \
      | openssl x509 -noout -subject -enddate 2>/dev/null | tr '\n' ' '
    echo
  done
fi
