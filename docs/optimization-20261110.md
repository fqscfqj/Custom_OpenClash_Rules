# OpenClash 优化实施记录（2026-11-10）

## 环境与范围

- OpenWrt 25.12.5，OpenClash 0.48.013，Mihomo `Meta alpha-g478af2a`。
- 本次已在路由器本地部署并只重启一次 OpenClash；对应配置、测试与操作说明一并保存在仓库中。
- 不改变 BT/PT 全 LAN 端口直连、国内原生 IPv6、DHCPv6-PD、原有业务策略组选择、公网面板配置和纯 IP 嗅探设置。
- 分流规则继续由原有订阅管理；可靠性修改由本地 `Custom_Clash` 原生覆写模块统一管理，订阅刷新不会移除它。重新下载模块前应确认远程内容已包含本次修改，避免旧 CDN 缓存覆盖本地版本。

## 出口与健康检查

[原生覆写模块](../cfg/overwrite/Custom_Clash.conf) 保留原有分组名称和面板选择：

```text
自建节点自动选择 / 下载自动选择（fallback）
  1. 自建节点池（url-test，仅自建节点）
  2. 美国备用池（url-test，美国节点且排除自建）
```

- 当前主代理、AI、YouTube、下载仍指向原来的自建组，正常情况下仍使用同一自建节点。
- 自建故障时仅回退美国节点。备用 IP、服务解锁情况仍可能不同；没有声称验证所有 AI 服务的登录或风控。
- 空自动组使用 `empty-fallback: REJECT`。面板仍保留显式直连选项，但不再因筛选为空而隐式直连。
- 上层 fallback 每 120s 非惰性检查，Provider 每 300s 检查，超时 3000ms，连续两次连接失败触发检查。启动和 Provider 初次加载需要预热，现有连接不保证无损迁移。
- 固定探测地址为 `https://1.1.1.1/cdn-cgi/trace`，避免探测域名依赖经主出口的 DoH。该探测不衡量吞吐、丢包或具体业务解锁。
- Provider 覆写 `skip-cert-verify: false`，订阅转换选项也已改为 `false`。当前自建节点和两个美国备用节点已验证可用；未假设所有其他地区节点都健康。

## DNS 与 IPv6

[firewall4 规则](../cfg/firewall/90-openclash-ipv6-dns.nft) 安装在路由器 `/etc/nftables.d/90-openclash-ipv6-dns.nft`，在 `inet fw4` 内创建 `oc_ipv6_dns_redirect` 基础链。

- 仅匹配 `br-lan` 入站的 IPv6 TCP/UDP 53，redirect 到 Mihomo `7874`。
- 接管指定路由器 IPv6 地址和硬编码境外 IPv6 DNS 的普通 DNS 查询；不接管路由器自身的查询，不改变 WAN 入站策略。
- 国内继续返回真实 AAAA，境外按当前 Fake-IP 策略不返回 AAAA；未引入 `fake-ip-range6`。
- IPv4 DNS 仍由 OpenClash 原生规则管理，WAN 绕过端口 `53` 保持不变。
- 不拦截 DoH/DoT、缓存 AAAA 或字面 IPv6 出站；没有恢复境外 IPv6 出站拒绝策略。
- OpenClash 停止后持久化 IPv6 DNS 规则仍在，查询失败而不会退回明文上游。要停用该 DNS 方案，应同时撤下该规则。
- 已做 `fw4 check` 及运行规则验证；未为测试再执行完整 firewall reload 或路由器重启。

## 数据库与维护

内核 `geodata-mode: true`，已启用 `enable_geoip_dat=1` 和 `geoip_auto_update=1`，并实际下载、校验、部署新的 DAT 数据库。

数据源：`https://testingcf.jsdelivr.net/gh/Loyalsoldier/v2ray-rules-dat@release/geoip.dat`。

路由器本地时区为 Asia/Shanghai。保留原生 OpenClash 定时任务，避免多个更新同时争用配置和缓存：

| 周一时间 | 任务 |
| --- | --- |
| 02:00 | GeoIP DAT |
| 03:00 | GeoSite |
| 04:00 | 中国大陆 IPv4/IPv6 网段 |
| 05:00 | Country MMDB |
| 06:00 | 订阅配置 |

原生任务在数据改变时可能重启服务，以上是错峰而非原子批量更新；不能保证每周只重启一次。非 OpenClash 定时任务未修改。

## 验证结果

- [回归测试](../tests/verify_overwrite.rb) 使用路由器已安装的原生 YAML 引擎，覆盖删除 Fake IPv6、容灾顺序、空组保护、TLS、原有 UDP/探测周期/AI 选择/规则保留和重复执行一致性。
- 独立实例使用回环控制端口 `19090`、代理端口 `17993`、DNS 端口 `17874` 和独立缓存，不抢占线上端口。故障注入将自建池改为拒绝后，确认切到独立美国备用池，Google HTTPS 返回 `204`；测试实例已停止。
- 新 GeoIP DAT 通过实际规则的内核配置校验，启动后无对应 error/fatal 日志。
- 线上自建池和两个美国备用节点的固定 IP 健康检查均成功。
- Windows LAN 客户端通过 IPv4 DNS、路由器 IPv6 DNS、硬编码境外 IPv6 DNS 查询 Google A 均返回 Fake-IP；IPv6 UDP 和 TCP 均已验证。
- 经路由器 IPv6 DNS 查询 Google AAAA 为空，不再返回 `2001::1`；淘宝仍返回真实 AAAA。
- 单次客户端样本：Google `204` / 0.84s；淘宝原生 IPv6 `200` / 0.08s，不作为长期性能承诺。
- 本次没有重新测速大文件、测试全部 AI 业务或验证公网反代鉴权。

路由器上可重新运行覆写回归测试：

```sh
ruby /root/oc-backup-20261110-2301/stage/verify_overwrite.rb \
  /usr/share/openclash/YAML.rb /etc/openclash/overwrite/Custom_Clash
```

## 备份与回滚

修改前备份位于路由器 `/root/oc-backup-20261110-2301/before.tgz`，目录仅 root 可访问。包含原始 UCI、定时任务、订阅配置、覆写、自定义规则、历史缓存、GeoIP DAT 和运行配置；含凭据，不应提交到仓库。

[回滚脚本](../ops/rollback-openclash.sh) 已部署到同一备份目录，进行了 `sh -n` 检查，没有实际执行回滚。脚本会检查备份路径、IPv6 include 路径和校验和，停止 OpenClash、撤下新增 DNS 规则、恢复时间点备份并启动服务。

```sh
sh /root/oc-backup-20261110-2301/rollback.sh /root/oc-backup-20261110-2301
```

回滚会恢复备份时刻的配置和历史选择，之后的人工更改也可能被覆盖；有后续改动时应先另行备份。
