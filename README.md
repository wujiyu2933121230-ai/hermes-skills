# hermes-skills

给 Hermes Agent 用的 skills 集合。所有 skill 都通过 Hermes machines 的 `device` 参数在已登记机器上执行，不直接使用 ssh。

## Skills

### caddy-and-docker

Caddy 站点与 Docker/Compose 容器运维：安装修复、反向代理、静态网站、HTTPS/证书排查、容器日志/健康/端口/网络排查、镜像预检和磁盘清理。

### vps-ops

已登记 Hermes machines 的 VPS 日常运维：UFW 防火墙、DNS/IPv6、时区/时间同步、Swap、BBR/initcwnd、htb 限速、系统更新与磁盘清理、健康巡检、暴露面审计、延迟排查。不负责新机首次接入、SSH 密钥/端口/lock 等开荒操作。

## 怎么安装

把下面这段话发给你的 Hermes Agent：

```text
请帮我安装 caddy-and-docker 和 vps-ops 这两个 skill。
仓库地址：https://github.com/wujiyu2933121230-ai/hermes-skills
把仓库里的 skills/ 下这两个目录分别复制到你读取 skill 的位置（Hermes Agent：~/.hermes/skills/），装好后确认各自的 SKILL.md 存在，并告诉我它们能做什么。
```

使用前确保目标机器已经通过 `hermes machines add` 登记并 `allow` 给 agent 使用。
