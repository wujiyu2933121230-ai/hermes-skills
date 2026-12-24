# caddy-and-docker

## 功能

给 Hermes Agent 用的 Caddy 站点与 Docker/Compose 容器运维 skill。通过 Hermes machines 的 `device` 参数在已登记机器上执行：Caddy 安装/更新、反向代理、静态网站、HTTPS/证书排查，Docker/Compose 安装修复、日常操作、容器健康/端口/网络排查、镜像预检和磁盘清理。

不涉及 VPS 开荒、SSH 加固、改端口、UFW、DNS、Swap、BBR 等操作。

## 怎么安装

把下面这段话发给你的 Hermes Agent：

```text
请帮我安装 caddy-and-docker 这个 skill。
仓库地址：https://github.com/wujiyu2933121230-ai/hermes-skills
把仓库里的 skills/caddy-and-docker 整个目录复制到你读取 skill 的位置（Hermes Agent：~/.hermes/skills/），装好后确认 SKILL.md 存在，并告诉我它能做什么。
```

使用前确保目标机器已经通过 `hermes machines add` 登记并 `allow` 给 agent 使用。
