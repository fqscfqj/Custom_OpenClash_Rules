# Custom OpenClash Rules

面向 OpenClash + Mihomo（Meta）的订阅转换模板：国内/局域网优先直连，境外默认代理，保留独立下载、AI、流媒体和地区策略组。**不是可直接导入的完整订阅，不包含节点或凭据；不面向旧版 Clash 内核。**

## 本轮重构

本轮仅修改仓库，**尚未部署到路由器，也未实测你的线路吞吐**。此前部署环境为 OpenWrt 25.12.5 + OpenClash 0.48.013 + Mihomo Meta，见 [历史实施记录](docs/optimization-20261110.md)。

- **下载真正独立**：新配置的「⬇️ 下载专用」默认指向「⬇️ 下载自动选择」，不再跟着网页主出口切换。
- **区域匹配更可靠**：忽略大小写，识别国旗、地区名称和带边界的国家码，避免 `RUS` / `AUS` 被 `US` 误收；排除流量、到期等订阅信息节点。
- **容灾兼容内联节点和 Provider**：辅助池使用 `include-all`；自建优先、独立美国备用的次序不变，清除上层残留筛选，空组拒绝而非静默直连。
- **DNS 不再绑定某地运营商**：国内/节点自举使用阿里和腾讯公共 DNS；境外保留固定 IPv4 DoH，局域网 DNS 策略不会被 DIRECT 重新解析覆盖。
- **国内 CDN/IPv6 更一致**：基础模板显式跳过国内/私有域名 Fake-IP，不依赖 OpenClash 动态注入；Play 境内 CDN 同时获得直连规则与国内 DNS。
- **保留应用选择的 CDN**：TLS 嗅探只补充域名分流，不覆盖目标地址；HTTP 保留原有行为。辅助池默认隐藏，面板仍保留所有业务/地区选择。

## 快速上手

### 1. 设置订阅转换模板

在 OpenClash 的配置订阅中使用：

```text
https://raw.githubusercontent.com/fqscfqj/Custom_OpenClash_Rules/refs/heads/main/cfg/Custom_Clash.ini
```

[兼容入口](cfg/Custom_Clash_IPv6.ini) 与 [推荐入口](cfg/Custom_Clash.ini) 内容完全相同，均引用 [唯一基础模板](cfg/Custom_Clash_Base.yaml)；IPv6 由路由器 UCI 控制，入口名称不决定行为。

### 2. 启用原生覆写模块（完整容灾必需）

运行状态 →「覆写模块」→ 添加订阅链接 → 保存，然后重启 OpenClash：

```text
https://raw.githubusercontent.com/fqscfqj/Custom_OpenClash_Rules/refs/heads/main/cfg/overwrite/Custom_Clash.conf
```

[覆写模块](cfg/overwrite/Custom_Clash.conf) 在配置生成后处理空组保护、探测超时、TLS 校验、辅助候选池和自建/下载 fallback。**未启用模块时，订阅转换只能生成标准 url-test 组，不具备上述完整保护。** 模块若是本地文件，需要自行更新内容；`reload` 不会重跑模块。

模块还会移除转换器给空内联地区组填入的 `DIRECT` / `COMPATIBLE`，并加入不可用的 `REJECT` 占位，避免空数组无法通过核心校验或静默直连；真实节点仍正常参与自动选择。未启用模块时，空内联地区组仍可能静默直连。

> 本地尚未推送的改动不会被这些 raw URL 读到。需先将改动发布到你的分支，并相应替换入口、基础模板、模块链接。不要将节点或密码提交到仓库。

### 3. 核对关键设置

| OpenClash 设置 / UCI | 建议 |
| --- | --- |
| 仅代理命中规则流量 `enable_rule_proxy` | `0`，否则漏网之鱼可能被改成直连 |
| 进程匹配 | 明确选择 `OFF`，路由器透明代理不依赖进程规则 |
| 自定义上游 DNS 服务器 | 使用模板内置 DNS 时关闭，避免模板被再次覆盖 |
| DNS 劫持 `enable_redirect_dns` | `2`（防火墙转发） |
| WAN 绕过端口 `wan_ac_black_ports` | 包含 `53`，让 UDP DNS 进入后续 redirect |
| 追加上游/默认 DNS | 关闭；dnsmasq 不应再指向 `127.0.0.1#7874` |
| IPv4-only | `ipv6_dns=0`、`ipv6_enable=0` |
| 国内原生 IPv6 + 境外 Fake IPv4 | `ipv6_dns=1`、`ipv6_enable=0`；Fake-IP IPv6 CIDR 留空/禁用 |

使用国内 IPv6 时还需在 firewall4 部署 [LAN IPv6 DNS include](cfg/firewall/90-openclash-ipv6-dns.nft)，默认接口为 `br-lan`、目标端口 `7874`，不同拓扑需调整。它不会随 OpenClash 停止自动删除，停用方案时必须一并撤下。不要为此关闭仍需给下级设备委派前缀的 DHCPv6-PD。

## 默认出口与手动控制

| 策略组 | 新配置默认 |
| --- | --- |
| 🚀 手动选择 | ♻️ 自动选择（非下载专用节点中按延迟选） |
| ⬇️ 下载专用 | ⬇️ 下载自动选择 |
| 🏠 自建节点自动选择 / ⬇️ 下载自动选择 | 自建节点池 → 美国备用池（需覆写模块） |
| 🤖 AI服务 / 📹 YouTube / 其他业务 | 保留原有主代理默认，可手动固定地区 |
| Ⓜ️ 微软服务 | 🎯 全球直连 |
| 🛑 广告拦截 | REJECT，可切直连排查误杀 |
| 🐟 漏网之鱼 | 🚀 手动选择，避免未知流量默认直连 |

- 保留旧组名和 `profile.store-selected: true`，**已有面板选择不会因重构自动重置**。老用户需在面板把「下载专用」切到「下载自动选择」一次。
- 自建故障只回退美国节点，不擅自切到其他国家；没有自建且没有匹配美国节点时，该路径不可用。可以显式改选主代理/地区组，不会隐式直连。
- 区域/自建筛选依赖节点名称，不是地理定位；自建节点需在名称包含「自建」。自签名节点需配置可信证书，模块不会统一跳过验证。
- 信息节点通过名称关键字过滤；真实节点若恰好包含「流量/官网/重置/traffic/reset」等词也可能被排除，应调整节点命名或过滤词。
- AI 登录/风控更适合固定地区或单节点；自动最低延迟不代表业务解锁，也不保证出口 IP 稳定。
- 自动组手动点节点可能被 `cache.db` 持久固定，重启不会解除。面板选择「取消固定」，或对对应自动组调用 `DELETE /proxies/<URL编码组名>`；select 组不适用。

## DNS 与分流边界

- 节点和 DNS 服务器自举始终用直连 IP DNS：`223.5.5.5`、`119.29.29.29`，不依赖代理先建立。它们不一定在你的运营商上最快；可实测后替换为可直连、可靠的本地 DNS，**不要全部换成依赖代理的 DoH**。
- 默认/境外解析使用 `https://1.1.1.1/dns-query`、`https://8.8.8.8/dns-query`，`respect-rules` 配合公共 DNS IP 代理规则经主出口查询，不强制 HTTP/3。国内明文 DNS 和节点自举查询仍对本地网络可见，不能称为“全 DNS 加密”。
- 国内、Microsoft、Apple DNS 优先国内解析；Play 的 `xn--ngstr-lra8j.com` 例外优先国内解析与直连，且必须在 `GEOSITE,google-play` 前匹配。
- `.lan` / `.home.arpa` / 私有域名交给 `127.0.0.1:53` 的 dnsmasq；需保证 dnsmasq 的上游不指回 Mihomo，否则会回环。`.local` 设备发现主要依赖 mDNS，不靠公共 DNS 解决。
- IPv6 开启时，国内过滤域名返回真实 AAAA；普通境外 Fake-IP 域名无 fake IPv6。**真实 IP 例外（如 DDNS、Tailscale、Qoder）可能仍返回 AAAA**，并不保证所有境外服务均走 IPv4。
- 普通 TCP/UDP 53 接管不等于完整防绕过；自带 DoH/DoT、缓存 AAAA、字面 IPv6 不受其限制。浏览器“安全 DNS”请关闭或明确纳入代理。

规则继续保留原有优先级：本地/Play 例外 → 专用业务/轻量广告/自定义规则 → 国内兜底 → 聚合国外分类 → DNS 端口保护 → BT/PT 端口直连 → 漏网之鱼。

PikPak 按用途分流：官网/API/登录/地区检测域名（`mypikpak.com`、`mypikpak.net`、`pickpackapp.com`、`pikpak.io`、`pikpak.me`、`pikpakdrive.com`）列入[自定义代理规则](rule/Custom_Proxy_Domain.yaml)，走 `🚀 手动选择`；下载/播放直链、WebDAV 与客户端 PCDN 加速节点（`dl-*`、`vod*`、`dav.mypikpak.com`、`dl.pikpak.io` 及已知 `sandai.net` 加速节点）在[自定义直连规则](rule/Custom_Direct_Domain.yaml)中优先匹配并走 DIRECT，不占用代理流量，也不再保留独立的 Pikpak 策略组。

**BT/PT 兼容优先的取舍未变**：[端口直连规则](rule/Custom_Port_Direct.yaml) 对所有 LAN 客户端生效，未被前面规则识别的非 80/443 流量多数直连（排除 53/784/853/5353/8853）。其他自定义端口也可能直连，不是严格的“仅国内直连”方案。固定下载机可按源 IP 在 OpenClash 访问列表 `RETURN` 绕过纯 IP 对等流量。

## 延迟、故障切换与吞吐

- 固定 IP 健康探测：`https://1.1.1.1/cdn-cgi/trace`，覆写后要求 HTTP `200`。候选组统一 `300s`、`50ms` 容差（无模块时下载组 `20ms`）；Provider 周期保留 OpenClash 生成值，通常 `300s`。
- 上层 fallback `120s`、非惰性探测；所有 url-test 与 Provider 在覆写后非惰性、`3000ms` 超时，自动组连续两次拨号失败触发强制检查。大量节点会增加探测开销，不盲目设为几十秒。
- Provider 节点主要按 Provider 健康检查周期测速，**只改自动组 interval 不等于缩短 Provider 周期**。可在 OpenClash 调整 `urltest_interval_mod`，但要考虑节点数量与流量消耗。
- 探测衡量可达性/握手延迟，**不测吞吐、丢包、视频缓冲或 AI 解锁**。同一探测地址也会有单点误判；如需更换，应同步修改两份入口与覆写中的组/Provider URL 和预期状态码。
- 切换影响新连接，不迁移已建立的下载/视频连接；应用应重试。空池拒绝不是可用性保证。
- 保留 `tcp-concurrent`、`unified-delay`、Fake-IP/选择缓存，显式 `keep-alive-interval: 30`。不强制 QUIC、TFO、MTU 或负载均衡，避免破坏出口稳定性。

## 更新、验证与回滚

1. 先备份 UCI、原订阅配置、覆写模块及重要面板选择；模块不要重复添加，旧自定义覆写脚本若仍在运行需移除重复逻辑。
2. 更新/发布模板和模块后，**重新下载订阅**，而非只重启。命令行参数是订阅配置名，不是 YAML 文件名：

```sh
/usr/share/openclash/openclash.sh '融合'   # 替换成实际订阅配置名；成功后会自行重启
```

3. 仅模块内容变更时更新模块并重启 OpenClash；运行配置里检查两个 fallback、两个辅助池、`empty-fallback: REJECT`、`health-check.enable: true`，以及 `fake-ip-range6` 不存在。
4. 运行仓库验证（本机或路由器均可；第二条需原生引擎）：

```sh
ruby tests/verify_templates.rb
ruby tests/verify_overwrite.rb /usr/share/openclash/YAML.rb cfg/overwrite/Custom_Clash.conf
/etc/openclash/core/clash_meta -t -d /etc/openclash -f /etc/openclash/<运行配置名>.yaml
```

5. 终端验证国内 A/AAAA、Google Fake-IP/空 AAAA、LAN 主机名、Play 实际下载；再验证自建失败后的美国备用。只测商店首页不能验证 APK CDN，延迟测试不能替代大文件测速。
6. 出现问题先恢复备份源配置/模块、重新生成；停用模块不会撤销模板本身改动。只回滚模块或只重启旧配置，都不等于完整回滚。历史 [回滚脚本](ops/rollback-openclash.sh) 依赖当时的专用备份，不能直接套到本轮。

本轮测试方法与限制见 [重构说明](docs/refactor-20261221.md)；历史详细排障与线路数据见 [历史归档](docs/history-202610-202611.md)。

[持续回归检查](.github/workflows/verify.yml) 在推送/合并请求时运行模板测试及 OpenClash `0.48.013` 对应固定提交的原生覆写测试；不执行路由器部署。

## 目录

- [cfg](cfg/Custom_Clash.ini)：订阅转换入口、基础模板与原生覆写
- [rule](rule/Download.yaml)：自定义规则集（Clash classical）
- [tests](tests/verify_overwrite.rb)：模板静态回归与原生 YAML 引擎回归
- [docs](docs/optimization-20261110.md)：使用边界、历史验证与迁移说明
