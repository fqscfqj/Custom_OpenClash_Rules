# Custom OpenClash Rules

个人用。路由器 OpenWrt 25.12.5 (x86/64) + OpenClash 0.48.013 + Mihomo Meta。

## 当前部署（2026-11-10）

- 原生覆写模块将“自建节点自动选择”和“下载自动选择”改为自建优先、独立美国节点备用的 `fallback`，保留原有面板选择与 AI 出口地区。
- 所有自动组空筛选时使用 `REJECT`，不再静默回退 `COMPATIBLE` / `DIRECT`；Provider 默认验证 TLS 证书。
- LAN 的 IPv4 和 IPv6 TCP/UDP 53 都转发至 Mihomo `7874`；国内原生 IPv6、DHCPv6-PD、BT/PT 端口直连保持不变。
- 已启用实际使用的 GeoIP DAT 更新，并将每周维护任务错开到周一 02:00 至 06:00。
- 部署、验证、维护时间和回滚说明见 [实施记录](docs/optimization-20261110.md)。下方保留有明确日期的历史测速与排障记录；现状以本节和实施记录为准。

## DNS 防泄漏

- 两个订阅入口 `cfg/Custom_Clash.ini` 与 `cfg/Custom_Clash_IPv6.ini` 内容完全一致，都引用唯一的基础模板 `cfg/Custom_Clash_Base.yaml`；IPv4/IPv6 的差异完全由路由器 UCI（`ipv6_dns`）决定，模板不再分两份。两套配置生成时均启用 Fake-IP。
- 默认与境外域名使用 Cloudflare/Google DoH，并由 `respect-rules` 与域名规则经代理连接；国内域名和命中 `DIRECT` 的目标使用国内 DNS，优先获得本地 CDN 结果。
- **DoH 解析器已固定为 IPv4 字面量**：`https://1.1.1.1/dns-query` / `https://8.8.8.8/dns-query`（`nameserver` 与 `nameserver-policy` 全部如此）。好处是不再需要为 DoH 域名做 bootstrap 解析、DNS 查询固定走 IPv4（不会因为节点侧解析出 AAAA 而把 DNS 走到境外 IPv6），也规避了 `cloudflare-dns.com` 被污染的可能。这两个 IP 在 `rule/Custom_Proxy_Classical_IP.yaml` 中，`respect-rules` 下依旧经代理连接。
- 代理节点与 Provider 域名使用运营商 DNS 与阿里 DNS 直连解析，确保 Mihomo 冷启动、Provider 缓存为空时也能先取得节点，避免 DoH 自举回环。
- **防回归约束：**不要把 `default-nameserver` 或 `proxy-server-nameserver` 全部替换成依赖代理的 DoH；历史提交 `1a09574` 曾因此造成冷启动自举回环，`05aaed2` 已恢复可靠的直连解析链路。
- 新生成配置的“🚀 手动选择”默认使用“♻️ 自动选择”；“🎯 全球直连”保留为手工回退选项。Provider 首次加载失败时可先手动切至直连排障。
- OpenClash 使用**「防火墙转发」**（`enable_redirect_dns=2`）：IPv4 DNS 由原生规则 redirect 到 Mihomo `7874`；LAN IPv6 DNS 由持久化 firewall4 include 转发到相同端口。Dnsmasq 保留 DHCP 与本地租约名解析；关闭“追加上游 DNS”和“追加默认 DNS”。
- 如使用配置文件内置 DNS，请关闭 OpenClash 覆写设置里的“自定义上游 DNS 服务器”，不要只关闭“追加上游 DNS”。
- 如必须启用“自定义上游 DNS 服务器”，需在下方“设置自定义上游 DNS 服务器”中至少添加一条 `NameServer` 组服务器，否则 OpenClash 会提示 `配置文件 DNS 选项下的 Nameserver 必须设置服务器`。
- 端口直连规则已排除 53/784/853/5353/8853，避免 DNS/DoT/DoQ 被直连放行。
- 浏览器或系统如果启用了“安全 DNS”，请关闭，或确保对应 DoH 域名/IP 会命中代理规则。

## Google Play 无法更新/下载（境内 CDN 被误送代理）

**症状：** 商店能正常浏览，但点「更新」后一直停在「正在等待下载」或进度 0%，换节点也没用，其他应用上网正常。

**原因：** Play 的 APK 下载走 `rr1|rr2|rr3---sn-*.xn--ngstr-lra8j.com`，该域名解析到**境内** GGC 缓存节点（实测 `114.250.66.2`，北京联通，ping 19ms）。它命中 `GEOSITE,google-play` 被送进代理后，境外节点既解析不出这个域名、也回连不了这个境内 IP，每次 12s 超时；Play 每 13 秒重试一次，于是永远「等待下载」。

**实测（2026-10-30，本线路）：**

| 路径 | 结果 |
| --- | --- |
| 经代理（🇭🇰 香港S02）访问 `rr1---sn-2x3eenez.xn--ngstr-lra8j.com` | 12s 超时（`curl` 返回 000） |
| 直连同一域名（`--resolve` 到 `114.250.66.2`） | 404，0.08s |
| 修复后（规则直连） | 404，0.078s，`/rules` 中 `hitCount` 增长 |

**修复：** 必须**先于** `GEOSITE,google-play` 直连。写进 `Custom_Direct_Domain` 无效——那个规则集排在 `GEOSITE,google-play` 之后：

```
ruleset=🎯 全球直连,[]DOMAIN-SUFFIX,xn--ngstr-lra8j.com
ruleset=🚀 手动选择,[]GEOSITE,google-play
```

该顺序已固定在 `cfg/Custom_Clash.ini`。要点：`GEOSITE,google-play` 只该覆盖商店页面/API（`play.googleapis.com`、`play-fe.googleapis.com`、`play-lh.googleusercontent.com`），**不能**把境内 CDN 域名一起塞进代理。

路由器侧临时生效（不动订阅）用 OpenClash「自定义规则」：该文件被插到规则表**最顶部**，但必须同时打开 `enable_custom_clash_rules`，否则整份文件被忽略（这是最容易漏的一步）：

```
uci set openclash.config.enable_custom_clash_rules='1'
uci commit openclash
# /etc/openclash/custom/openclash_custom_rules.list 的 rules: 下加一行
#   - DOMAIN-SUFFIX,xn--ngstr-lra8j.com,DIRECT
/etc/init.d/openclash restart
# 验证：该规则应为 index 0
curl -s -H "Authorization: Bearer <secret>" http://127.0.0.1:9090/rules | head -c 200
```

**排查要点：** 用 `/dns/query` 看真实解析（绕过 fake-ip），再看 `/rules` 的 `hitCount`；只测「商店能不能打开」会误判——浏览和下载走的是不同域名。

## 原生覆写模块（替代配置脚本）

原先用 `script/openclash_custom_overwrite.sh`（ruby 解析回写 YAML）在配置生成后注入几处设置。现在改为 **OpenClash 原生「覆写模块」** `cfg/overwrite/Custom_Clash.conf`：不需要往路由器部署任何脚本，语法与 OpenClash 自带的 `res/overwrite/default` 同源。

`[YAML]` 段在 `yml_change.sh` / `yml_rules_change.sh` 之后合并，因此能覆盖订阅转换与插件脚本的输出。当前职责：

| 目标 | 覆写写法 | 作用 |
| --- | --- | --- |
| `dns.fake-ip-range6` | `fake-ip-range6-:` | 删键，保持境外域名不生成 Fake IPv6 |
| 自建池、美国备用池 | `proxy-groups+` | 独立候选池，美国备用池排除自建节点 |
| 自建、下载自动选择 | `proxy-groups*` | 改为 `fallback`，自建优先、美国备用，120s 非惰性探测 |
| 全部 `url-test` | `<proxy-groups>*` | 固定 IP 探测、空组 `REJECT`、3s 超时、连续两次失败触发检查 |
| proxy-provider | `proxy-providers*` | 固定 IP 探测、非惰性检查、3s 超时、TLS 证书验证 |

健康检查使用 `https://1.1.1.1/cdn-cgi/trace`，避免出口故障时依赖经该出口解析探测域名。它只衡量可达性和延迟，不代表下载吞吐。Provider 仍每 300s 检查，上层 fallback 每 120s 检查，不承诺无损或瞬时切换。

**部署（二选一，改完必须重启 OpenClash；`reload` 不会重跑覆写）**

LuCI（推荐，可定时更新）：运行状态页 →「覆写模块」按钮 → `+ 添加新模块` → 订阅链接 → 填入下面地址 → 保存 → 重启 OpenClash。

命令行（本地文件）：

```sh
curl -sSL -o /etc/openclash/overwrite/Custom_Clash \
  https://raw.githubusercontent.com/fqscfqj/Custom_OpenClash_Rules/refs/heads/main/cfg/overwrite/Custom_Clash.conf
uci add openclash config_overwrite
uci set openclash.@config_overwrite[-1].name='Custom_Clash'
uci set openclash.@config_overwrite[-1].type='file'
uci set openclash.@config_overwrite[-1].enable='1'
uci set openclash.@config_overwrite[-1].order='3'
uci add_list openclash.@config_overwrite[-1].config='all'
uci commit openclash && /etc/init.d/openclash restart
```

验证：

```sh
grep -nE 'Overwrite Module|Load YAML Override Block' /tmp/openclash.log
# 生成配置里不应再有 fake-ip-range6，且下载组应有 max-failed-times
grep -nE 'fake-ip-range6|max-failed-times' /etc/openclash/<配置名>.yaml
```

**让模板改动生效（更新订阅）**

`custom_template_url` / `.ini` / 基础模板的改动只在**重新下载订阅**时才会被转换服务读到；重启 OpenClash 只是拿 `config/` 里已有的源配置重新生成一遍，不会重新拉取模板。命令行等价于 LuCI 配置页的「更新」按钮：

```sh
/usr/share/openclash/openclash.sh '融合'    # 参数是「配置名」，不是文件名
```

- 参数必须是订阅的**配置名**（如 `融合`）。传 `融合.yaml` 会被函数里的文件名过滤挡掉并**静默 `return 0`**：退出码 0、日志无输出、配置不变，看起来像“更新成功”。LuCI 传的同样是配置名。
- 要前台执行：BusyBox 环境**没有 `nohup`**，`nohup ... &` 只会打印 `nohup: not found` 后失败。
- 更新成功后脚本会自行重启 OpenClash，不需要再手动 `restart`。

**实测记录（2026-10-08，OpenWrt 25.12.5 + OpenClash 0.47.171 + mihomo alpha-g9f053c4）**

- **与旧脚本等价**：同一份源配置分别经原生覆写模块与 `script/openclash_custom_overwrite.sh`（旧 ruby 版）生成后逐字段比对，28 个策略组 / 3 个 proxy-provider 语义完全一致，只有下载组内注入键的书写顺序不同（YAML 映射无序，不影响结果）。
- **删键用真实引擎验证**：把 `fake-ip-range6: fd00::/112` 注入一份临时配置副本，再用 `ruby -rYAML -I /usr/share/openclash -e 'YAML.overwrite_run(ARGV[0], ARGV[1])'` 跑 `[YAML]` 段，该键被删除；线上生成配置里同样不存在。
- **组过滤按名字生效**：只有 `⬇️ 下载自动选择` 拿到 `max-failed-times: 2` / `lazy: false` / `timeout: 3000`，`♻️ 自动选择` 未被改动；3 个 provider 的 `health-check.timeout` 都变成 3000ms，`interval: 300` 保留。
- **无重复注入**：删除旧 ruby 脚本后，每轮生成日志只有一条 `Processing Overwrite Module【Custom_Clash】`，不再出现两份注入。
- **迁移后实测通过**：删掉旧脚本、只留覆写模块，冷重启后 `fake-ip-range6` 不存在、下载组四项注入齐全、国内域名拿到真实 AAAA、境外 AAAA 为空、代理链路正常（当时还挂着 IPv6 兜底脚本，该脚本于 2026-10 移除，见「IPv6 分流」）。

- 操作符速查：`key` 默认合并、`key!` 强制覆盖、`key+` 追加、`key-` 删键/删元素、`key*` 按 `where` 条件批量更新（`set` 里同样支持这些后缀）。`[YAML]` 段里以 `#` / `;` 开头的行会被忽略，不写进配置。
- 该文件的行为已按 OpenClash `YAML.rb` 覆写引擎做过等价验证：删键、按名字/键名批量更新、以及“只改目标字段、其余字段保留”均符合预期。
- 该文件按行送进 ruby 覆写引擎（`[YAML]` 段），仓库已用 `.gitattributes` 固定为 LF（`*.conf text eol=lf`），避免 Windows 检出后每行尾部带 `\r`。
- `script/` 目录已删除：原先的 IPv6 兜底脚本已随「防火墙转发」一起移除（见「IPv6 分流」）；配置生成阶段不需要任何脚本。
- **迁移提醒**：路由器上若还留着旧的 `/etc/openclash/custom/openclash_custom_overwrite.sh`（本仓库旧版脚本），请删除它或恢复成 OpenClash 自带的模板内容，否则会和覆写模块重复执行同样的注入（结果相同但日志会有两份）。
- 停用/回滚：把该模块 `enable` 置 0（`uci set openclash.@config_overwrite[N].enable='0'`）或 `uci delete openclash.@config_overwrite[N]`，再重启 OpenClash 即可；删除后不会残留任何配置改动（覆写是每次生成时重新套用，不是一次性写入）。

## IPv6 分流：国内原生 IPv6，境外一律 IPv4

### 设计目标

- **国内服务**：返回真实 A + 真实 AAAA，终端优先走运营商原生 IPv6，完全不经过内核与代理（省 CPU、延迟最低）。
- **翻墙流量**：只返回 `198.18.0.0/16` 的 fake IPv4，**AAAA 为空**；终端只能走 IPv4 → 透明代理 → 节点 IPv4 出口。国外 IPv6 线路质量差且不可控，因此翻墙流量不碰 IPv6。
- **IPv6 透明代理保持关闭**（`ipv6_enable=0`）：IPv6 流量不进入内核，既避免 IPv6 被节点以 IPv6 出口送出，也避免多一套 tproxy6/规则开销。

### 实测记录（Mihomo alpha-g88dcbf7 / OpenClash 0.47.168，2026-10）

在路由器上用独立端口起临时内核实测 `A` / `AAAA`（不改动线上配置）：

| `ipv6` | `dns.ipv6` | `fake-ip-range6` | 国内域名 AAAA | 境外域名 AAAA | 结论 |
| --- | --- | --- | --- | --- | --- |
| true | true | 不写 | 真实（如 `2408:871a:...`） | 空 | ✅ 目标形态 |
| true | true | `fd00::/112` | 真实 | `fd00::x`（fake ULA） | ❌ 境外拿到无法路由的地址 |
| true | true | `fdfe:dcba:9876::1/126` | — | — | ❌ 内核 fatal：`ipnet don't have valid ip`，起不来 |
| false | true | 不写 | 空 | 空 | ❌ 国内也失去 IPv6 |
| true | false | 不写 | 空 | 空 | ❌ 同上 |

由此得到三条硬约束：

1. `ipv6: true` 与 `dns.ipv6: true` **必须同时为 true**。任缺其一，AAAA 会被整体清空，国内也会退化成纯 IPv4。
2. **绝对不要设置 `fake-ip-range6`**。它一旦有值，境外域名就会拿到 fake IPv6，终端会优先尝试这个无法路由的地址。“境外没有 AAAA”正是靠“不写这个键”实现的。
3. OpenClash 覆写里的「Fake-IP Range (IPv6 Cidr)」保持留空/Disable；原生覆写模块 `cfg/overwrite/Custom_Clash.conf` 会用 `fake-ip-range6-:` 再删一次该键作为防回归守卫（详见「原生覆写模块」）。

### 生效链路

前提：LAN 的 IPv4 DNS 请求会先被 nftables 重定向到内核 `7874`（`enable_redirect_dns=2`，见「已移除 IPv6 兜底脚本」一节），Dnsmasq 不参与解析。

1. OpenClash 在 `dns.fake-ip-filter` 中自动注入 `rule-set:oc-cn-domain`（需要 `china_ip_route` 非 0），国内域名因此跳过 fake-IP。
2. 这些域名按 `nameserver-policy` 的 `geosite:cn` 用国内 DNS 解析 → 得到真实 A + 真实 AAAA。
3. 其余（境外）域名进入 fake-IP 池只分配 IPv4，`AAAA` 查询返回空。
4. 终端拿到真实 AAAA → 直接走原生 IPv6，内核完全不参与；拿到 fake IPv4 → 被 `openclash` 链 redirect 进内核 → 按规则走代理。
5. 境外域名的 IPv4 fake-IP 只能在内核里映射回域名，因此域名规则（`GEOSITE`/`RULE-SET`）依然生效。

### 路由器侧必须一致的设置

| LuCI 位置 | UCI | 应为 | 说明 |
| --- | --- | --- | --- |
| 覆写设置 → IPv6 | `ipv6_dns` | `1` | 同时写出 `ipv6: true` + `dns.ipv6: true`；这是国内拿到 AAAA 的前提 |
| 覆写设置 → IPv6 | `ipv6_enable` | `0` | IPv6 不进内核，避免境外 IPv6 被代理/被节点以 IPv6 送出 |
| 覆写设置 → IPv6 | `fakeip_range6` / `fake_ip_range6_enable` | 留空 / `0` | 见上面硬约束 2、3 |
| 覆写设置 → 规则 | `enable_rule_proxy` | `0` | 见「路由器与 BT/PT」中的说明 |
| 插件设置 → DNS | `enable_redirect_dns` | `2` | 防火墙转发：LAN 的 `53` 直接 redirect 到内核 `7874`，Dnsmasq 不参与解析 |
| 访问控制 → WAN 绕过端口 | `wan_ac_black_ports` | `53` | 让境外 UDP 53 落到 DNS 劫持，而不是被 `openclash_mangle` 的透明 UDP 代理接走 |
| 配置文件订阅 | `custom_template_url` | `.../cfg/Custom_Clash.ini` | 推荐入口；与 `Custom_Clash_IPv6.ini` 内容完全一致，两者可互换 |
| 配置文件订阅 | `chnr6_custom_url` | 可保留或删除 | 原供 IPv6 兜底脚本取“中国大陆 IPv6”白名单；脚本已移除，留着无副作用 |

切换方式（命令行，改完重启 OpenClash 即会重新生成配置）：

```sh
uci set openclash.config.ipv6_dns='1'
uci set openclash.config.ipv6_enable='0'
uci set openclash.config.enable_rule_proxy='0'
uci delete openclash.config.fakeip_range6 2>/dev/null
uci set openclash.@config_subscribe[0].custom_template_url='https://raw.githubusercontent.com/fqscfqj/Custom_OpenClash_Rules/refs/heads/main/cfg/Custom_Clash.ini'
uci commit openclash
/etc/init.d/openclash restart
```

### IPv6 DNS 接管（2026-11）

LAN 的 IPv4 TCP/UDP 53 由 OpenClash 原生 `openclash_dns_redirect` 链接管，IPv6 TCP/UDP 53 由 [firewall4 规则](cfg/firewall/90-openclash-ipv6-dns.nft) 的 `oc_ipv6_dns_redirect` 链接管，目标均为 Mihomo `7874`。IPv6 规则仅匹配 `br-lan` 入站，不接管路由器自身的解析，也不开放 WAN 入站。

- IPv6 规则安装在 `/etc/nftables.d/90-openclash-ipv6-dns.nft`，由 firewall4 自动加载；不依赖被移除的自定义防火墙脚本。
- IPv4 仍必须把 `53` 放进 `wan_ac_black_ports`，让 UDP DNS 绕过较早执行的 TProxy，随后进入 DNS redirect。
- 终端即使指定路由器 IPv6 地址或硬编码境外 IPv6 DNS，普通 53 端口查询也会得到相同的分流结果：境外 Fake-IP/空 AAAA，国内真实 AAAA。
- 局域网租约域名仍通过 `nameserver-policy` 的 `+.lan: 127.0.0.1:53` 交给 dnsmasq；dnsmasq 不再指向 7874，不形成回环。
- 本轮没有恢复“拒绝非中国大陆 IPv6 出网”。自带 DoH/DoT、缓存 AAAA 和字面 IPv6 连接不受普通 53 端口劫持控制；这不是严格的全部 IPv6 防绕过方案。
- OpenClash 停止后，这条持久化 IPv6 DNS 规则不会自动删除；此时 IPv6 DNS 失败而不会回落到明文上游。需要停用时应同时撤下规则，参见实施记录中的回滚方法。

### 验证方法

```sh
# 1) 生成配置里应有 ipv6: true / dns.ipv6: true，且没有 fake-ip-range6
grep -nE '^ipv6:|^  ipv6:|fake-ip-range6' /etc/openclash/<配置名>.yaml

# 2) 国内域名要有真实 AAAA，境外域名必须为空（地址用路由器 IPv4）
nslookup -type=AAAA www.baidu.com 192.168.2.1     # 期望 2408:... 真实地址
nslookup -type=AAAA www.qq.com    192.168.2.1     # 期望 2408:... 真实地址
nslookup -type=AAAA www.google.com 192.168.2.1    # 期望无 Address（为空）
nslookup -type=A    www.google.com 192.168.2.1    # 期望 198.18.x.x

# 3) 确认劫持方式是防火墙转发，且 Dnsmasq 已退出解析链路
uci get openclash.config.enable_redirect_dns          # 期望 2
uci get openclash.config.wan_ac_black_ports           # 期望 53
nft list chain inet fw4 openclash_dns_redirect        # 期望 redirect to :7874
nft list set inet fw4 wan_ac_black_ports              # 期望 elements = { 53 }
uci show dhcp | grep '127.0.0.1#7874'                 # 期望为空

# 4) 境外 UDP DNS 与局域网主机名
dig @8.8.8.8 www.google.com A                         # 期望 198.18.x.x（境外 UDP 53 也被接管）
dig <主机名>.lan                                      # 期望对应 LAN IP
```

终端侧：`curl -6 https://www.taobao.com/` 应通；境外 IPv6 不再被快速拒绝（直连或超时），这是移除脚本后的预期行为。

2026-10-18 在本环境实测结果（`192.168.2.0/24`，DNS 指向路由器；已切防火墙转发并移除脚本）：

| 测试 | 结果 |
| --- | --- |
| `nslookup -type=AAAA www.baidu.com / www.taobao.com` | 真实 `2408:871a:...` / `2408:8719:...` |
| `nslookup -type=AAAA www.google.com / github.com` | 无 AAAA |
| 用路由器 IPv6 地址查 `www.google.com` AAAA | `2001::1`（上游污染应答，脚本移除后的已知缺口） |
| `curl -6 https://www.taobao.com/` | 200，约 0.1s |
| `curl -6 https://[2606:4700:4700::1111]/` | 不再 RST，约 8s 超时（无脚本兜底） |
| `curl -4 https://www.google.com/` | 200（经代理，约 0.5s） |

### 国外 IPv6 vs 代理 IPv4 实测对比（2026-10，本线路）

测试要点：**必须用字面 IPv6 地址 + `--resolve` 指定 SNI**，否则会被“境外域名本来就不返回 AAAA”的设计挡住，测不到线路真实质量。

| 目标 | 原生 IPv6 直连 | 经代理 IPv4 |
| --- | --- | --- |
| Cloudflare 站点（未被墙） | 200；connect 0.18–0.22s，TLS 0.42–0.88s，total 1.8–2.9s | 200；TLS ≈0.5s，total 1.2–1.9s |
| Google（被墙，真实 AAAA `2001:4860:482d:7700::`） | **12s 无响应直接超时** | 200（≈1.0s） |
| 20MB 下载 `speed.cloudflare.com` | 7.6 MB/s（61 Mbps） | 7.1 MB/s（57 Mbps） |
| 明文 DNS 查 Google AAAA | AliDNS 返回 `2001::1`（污染应答，连上就是黑洞） | — |
| ping6 RTT（CF/Google/Quad9） | 185–224 ms，0% 丢包 | ICMP 对照：8.8.8.8 199ms、9.9.9.9 296ms、1.1.1.1 不通 |
| 国内 IPv6（taobao） | 200；connect 0.016s，total 0.07s | 国内 IPv4 同样 200（0.10–0.19s） |
| 国内镜像 38MB 吞吐（TUNA） | IPv6 **48 MB/s** | IPv4 72 MB/s |

**结论：“境外一律走 IPv4 代理、不碰境外 IPv6”是有数据支撑的取舍**；现在靠“境外域名不返回 AAAA”实现，不再额外拦截 IPv6 出网。

- 吞吐没有优势：境外原生 IPv6 与代理几乎持平（7.6 vs 7.1 MB/s），TLS 反而更慢（0.42–0.88s vs ≈0.5s）。
- 行为不可预测：被墙站点即使拿到真实 AAAA 也完全不通（TCP 443 被阻断/黑洞），而未屏蔽站点能通 —— 结果是同一台设备上“有的站走 IPv6、有的站走 IPv4 代理”，排障困难。
- 明文 DNS 的 AAAA 会被污染：2026-10 实测 AliDNS 对 `www.google.com` 返回 `2001::1`。2026-11 已补齐 LAN IPv6 TCP/UDP 53 接管，普通硬编码 DNS 的这条绕过路径已修复；DoH/DoT、缓存 AAAA 和字面 IPv6 仍需另行管理。
- 国内 IPv6 收益明显（taobao 首字节 16ms、整页 70ms），因此 **国内保留 IPv6 + 境外一律 IPv4** 是当前线路下的最优组合。

当前没有 IPv6 拒绝规则，因此不需要白名单。若从历史版本恢复兜底脚本，白名单仍在脚本顶部：

```sh
NON_CN_IPV6_ALLOW="2606:4700::/32 2a06:98c1::/32"   # 例：Cloudflare
```

改完 `sh /etc/openclash/custom/openclash_custom_firewall_rules.sh` 立即生效（脚本每次 OpenClash 启动都会按此重建规则，不会残留旧条件）。

### 国内 IPv4 / IPv6 未受影响（实测确认）

- 国内域名 A 与 AAAA 都是**真实地址**（如 `www.taobao.com` → 真实 A + `2408:8719:...`），不是 `198.18.x.x`。
- 10 轮连续查询 + 20 次 5 秒间隔采样，结果完全一致（baidu=2、taobao=2、bilibili=4、163=1 条 AAAA），没有出现 AAAA 抖动；国内 IPv4 连通性正常（taobao/jd 200，0.10–0.19s）。
- 本次切换只改 DNS 劫持方式与 IPv6 兜底规则，IPv4 分流、端口直连与 BT/PT 的 IPv4 策略均不受影响（转发链仍只对 fake-IP 目标做 redirect）。

### IPv6 相关常见坑

- 启动日志里出现 `[Warning] Please Note That Network May Abnormal With IPv6's DHCP Server` 属**预期现象**：OpenClash 只要看到「IPv6 代理流量=关闭」且 LAN 的 DHCPv6 服务未禁用就会提示。本方案正是要“有 IPv6 地址、但 IPv6 不进内核”，忽略即可（该提示出现在 `/etc/init.d/openclash` 的 `ipv6_enable=0 && dhcp.lan.dhcpv6 != disabled` 分支）。
- **不要把 LAN 的 DHCPv6 服务一刀切关掉**。本环境存在下级设备做 DHCPv6-PD（`ip -6 route` 里能看到 `2408:...::/62 via fe80::x dev br-lan` 这类经 br-lan 的委派路由），关掉 DHCPv6 会直接断掉下级网段的 IPv6。只在“确认没有下级 IPv6 路由器/Mesh”时才考虑 `RA=server + DHCPv6=off` 的极简组合。
- 终端可继续只使用 DHCPv4 下发的路由器 IPv4 DNS。安装本仓库 IPv6 DNS include 后，来自 LAN 的路由器 IPv6 DNS 和硬编码境外 IPv6 DNS 的普通 TCP/UDP 53 也会被接管；DoH/DoT 和缓存 AAAA 仍不受这条规则约束。
- 修改 IPv6 相关设置后，务必让终端重新获取地址并清 DNS 缓存，否则旧 AAAA 会干扰判断。
- 只改 Clash YAML 不会关闭 OpenWrt 系统 IPv6。要彻底关掉公网 IPv6，需要停用 WAN6 的地址/前缀获取与委派，并把 LAN 的 `RA 服务`、`DHCPv6 服务`、`NDP 代理` 全部设为关闭，使终端不再获得可公网路由的 IPv6 地址（`fe80::/10` 链路本地地址仍会存在，属正常现象）。

### 两个订阅入口（内容一致，开关在 UCI）

- 两个订阅入口 `cfg/Custom_Clash.ini` 与 `cfg/Custom_Clash_IPv6.ini` 内容完全一致，都引用同一份基础模板 `cfg/Custom_Clash_Base.yaml`。
- 基础模板顶层写死 `ipv6: false`：`ipv6_dns=0` 时它就是最终值（AAAA 全空、国内外全走 IPv4）；`ipv6_dns=1` 时 `yml_change.sh` 会强制改写成 `ipv6: true` + `dns.ipv6: true`（国内原生 IPv6 + 境外 IPv4）。因此**真正的开关在 UCI，不在模板**。
- **推荐入口是 `cfg/Custom_Clash.ini`**——名字不再暗示 IPv4-only，两个入口产物完全一致。`cfg/Custom_Clash_IPv6.ini` 内容与它相同，仅为不打断历史 `custom_template_url` 配置而保留，可以随时互换或删除。
- 切换入口（改完重新下载订阅才会生效，见「原生覆写模块」里的更新订阅命令）：`uci set openclash.@config_subscribe[0].custom_template_url='.../cfg/Custom_Clash.ini' && uci commit openclash`；因为两个入口产物一致，切换本身不会改变任何行为。
- 两个入口模板的 DNS 均不使用 `dns.fallback`；域名 DNS 分流完全由 `nameserver-policy` 负责，避免未知域名回落到运营商明文 DNS。

## 路由器与 BT/PT

- BT 搜索站点（如 BTDigg、Snowfl、Torrentz2 等）单独归入“🔎 BT搜索”策略组；遇到锁区时可在该组手动切换节点。该组只控制搜索网站访问，不改变 BT/PT 下载端口的直连策略。
- `cfg/Custom_Clash_Base.yaml` 故意不写 `find-process-mode`。请在 OpenClash 覆写设置中明确选择 `OFF`，不要选择仅表示“不覆写”的“禁用/0”。
- 不要直接在基础 YAML 中写未加引号的 `find-process-mode: off`；YAML 1.1/中间转换器可能把 `off` 当作布尔值，历史提交 `5d33e5c` 至 `6c5cfc0` 已验证该问题会使最终配置失效。
- **「Rule Match Proxy Mode / 仅代理命中规则流量」（`enable_rule_proxy`）必须为 `0`。** 开启时 OpenClash 会在生成配置时改写规则：把 `GEOIP,<两位国家码>` 改成 `DIRECT`、把 `FINAL` 改成 `MATCH,DIRECT`，并追加一批 `PROCESS-NAME` 规则。实测后果是“🐟 漏网之鱼”整组失效、未匹配流量直接直连，与本文档设计相悖。
- 关闭“仅代理命中规则流量”后，本模板已经用 `rule/Custom_Port_Direct.yaml` 显式处理了 BT/PT 端口，不需要该功能重复插入对路由器透明代理无意义的进程名规则（`find-process-mode=off` 时这些进程规则本来也永远不匹配）。
- 固定 BT/Homelab 主机建议在 OpenClash“来源流量访问列表”中按源 IP、TCP+UDP、目标 `RETURN` 绕过纯 IP 流量。Fake-IP 域名流量仍可进入核心并按规则代理。
- `rule/Custom_Port_Direct.yaml` 有意对整个 LAN 生效：未被更高优先级规则命中的非 80/443 流量默认直连，保证任意内网设备使用 BT/PT 时都能直接连接对等端。
- 上述端口策略会让其他未识别的自定义端口流量一并直连；这是下载兼容性优先的取舍。
- IPv6 侧的 BT/PT 入站与直连不需要任何规则（本方案从不拦截入站方向），对等连接仍可用原生 IPv6。

## 策略组自动切换

2026-11 当前自建与下载组使用 `fallback`，候选池使用 `url-test`，参数由上方原生覆写模块统一管理。下列 2026-10 的下载节点、探测地址和参数记录用于解释内核行为及历史故障，不再代表当前下载组定义。

### 内核行为（对照 mihomo 源码确认）

- `url-test` 组的语义是「**在通过健康检查的节点里选延迟最低的那个**」，健康检查失败（超时、状态码不符）的节点会被排除。**理论上**节点掉线后组就会切走，但 provider 型组实测会出现“卡在已失效节点上”的情况（见下节），所以不能只依赖它。
- `tolerance` 只决定“要不要为了几毫秒去换节点”：当前节点延迟 > 最优节点延迟 + tolerance 才切。它不会阻止掉线切换，但会掩盖“另一个节点明显更快”的情况（差得不够多就不换）。
- **在面板里点某个节点 = 把它“固定”到该组**（`PUT /proxies/<组名>`）。被固定的节点只要还能通过健康检查就一直是它，**比它快得多的节点也不会被选中**；只有它探测失败时才回落到自动选择。
- `profile.store-selected: true`（本模板默认开启）会把这种固定写进 `cache.db`，**重启内核、重新生成配置后依旧生效**——排查“老是选到某个节点上就不移开”时先看 `fixed` 字段。手工选择（`🚀 手动选择`、`⬇️ 下载专用` 这类 select 组）依赖这个开关，所以不要关，要会解固定。
- `lazy` 默认 `true`：**组与 provider 都是**——没被使用时不做健康检查。组空闲一段时间后，一开始下载它可能还握着已经掉线的旧节点。
- 204 探测只测“握手快不快”，**测不出吞吐**：能秒回 204 但下载不动的节点会一直被当作“可用且最快”。

### 本仓库的设置

| 位置 | 设置 | 说明 |
| --- | --- | --- |
| `cfg/Custom_Clash.ini` | 下载组 `30,,20` | 只保留 tolerance 20ms；interval 对 provider 节点无效（见下） |
| `cfg/Custom_Clash.ini` | 其余组 `600,,50` | 低频测速，控制流量开销 |
| `cfg/overwrite/Custom_Clash.conf` | 组 `max-failed-times: 2`、provider `health-check.timeout: 3000` | 原生覆写模块在配置生成后注入，掉线切换真正生效的两处 |

`interval[,timeout][,tolerance]` 里只有 **interval 与 tolerance 会写进 Clash 配置**（订阅转换会丢弃 timeout），而 `max-failed-times` / provider 的 `health-check.timeout` 只能在配置生成后由原生覆写模块 `cfg/overwrite/Custom_Clash.conf` 注入（`[YAML]` 段在 `yml_change.sh` / `yml_rules_change.sh` 之后合并，可覆盖订阅转换与插件脚本的输出；见「原生覆写模块」）。

### 为什么“把组里的 interval 调小”没用（2026-10 实测）

OpenClash 会把机场订阅转成 **proxy-providers**，生成的自动选择组是这种形式：

```yaml
- name: "⬇️ 下载自动选择"
  type: url-test
  url: https://www.gstatic.com/generate_204
  interval: 30            # ← 对 provider 节点无效
  tolerance: 50
  use: [Provider_5876BE, Provider_30A0C0, Provider_BCBFC6]
  filter: "(下载专用|下载专享)"
proxy-providers:
  Provider_BCBFC6:
    health-check: {enable: true, url: https://www.gstatic.com/generate_204, interval: 300}   # ← 实际周期
```

- mihomo 只为 `proxies:`（内联节点）建组级健康检查；组里全是 `use:` 引入的 provider 节点时，组自己的 `interval` / `timeout` / `lazy` 都不会生效。
- 组级 URL 与 provider 的 `health-check.url` 相同时，mihomo 直接忽略组注册的健康检查任务（`registerHealthCheckTask` 里 `url == hc.url` 即 return），所以“用组里的 interval 覆盖 provider”这条路也走不通。
- 实测：`GET /providers/proxies/Provider_BCBFC6` 里节点的探测历史严格每 **300 秒**一条（13:52:58 / 13:57:58 / 14:02:58 / 14:07:58 / 14:12:58），正好等于 provider 的 `health-check.interval`。
- provider 的健康检查默认 `lazy`（只在被使用时测），所以组空闲时状态会一直陈旧。

### 实测到的“卡在死节点上”

2026-10-08 14:0x 在路由器上查 `⬇️ 下载自动选择`：

```json
{"now":"🇯🇵 日本S05 | 下载专用 | x0.01","fixed":"","type":"URLTest"}
```

- `fixed` 为空 ⇒ **不是被手动固定**，是组自己选的。
- 同一时刻 `GET /group/<组>/delay` 只有 `RN自建-下载专用-洛杉矶` 返回 223ms，S05/S06 都没返回；`Provider_BCBFC6` 里 S05/S06 的历史全是 `delay: 0`（不可用）。
- 即：**组会停在已经不可用的节点上**，直到内核重载。这与 mihomo 的两个已知 issue 描述一致（[#1758](https://github.com/MetaCubeX/mihomo/issues/1758)、[#1298](https://github.com/MetaCubeX/mihomo/issues/1298)：provider 型 url-test 组在当前节点失效后不切换）。

所以在这种结构下“掉线立刻切换”只能做到**尽量快**，做不到**保证**：

1. `max-failed-times: 2`：下载中途节点掉线 → 连续 2 次拨号失败（默认 5 次）立刻强制一次 provider 健康检查，几秒内把死节点判掉（脚本已注入）。
2. `health-check.timeout: 3000`：强制健康检查里每个死节点少等 2 秒（脚本已注入）。注意 provider 健康检查以 10 并发跑完全部节点，节点多时一轮本身就要几十秒。
3. 想缩短 provider 周期：`uci set openclash.config.urltest_interval_mod='120' && uci commit openclash`——OpenClash 会同时改写所有 provider 的 `health-check.interval` 和所有自动组的 `interval`。实测每轮 96 个节点，改成 120s 约等于把探测流量提到 2.5 倍。
4. 卡住时的手动补救：`DELETE /proxies/<组名>`（见下）或重启内核。

**最可靠的做法是不让这两个节点参与自动选择**：把 `cfg/Custom_Clash.ini` 里 `⬇️ 下载自动选择` 换成下面注释掉的那行（排除名字含“日本”的节点），需要时再到 `⬇️ 下载专用`（select 组）里手动指定它们。

### 排查与解除“固定节点”

```sh
# 路由器上执行。面板密码：uci get openclash.config.dashboard_password
PW=$(uci get openclash.config.dashboard_password)
G='%E2%AC%87%EF%B8%8F%20%E4%B8%8B%E8%BD%BD%E8%87%AA%E5%8A%A8%E9%80%89%E6%8B%A9'   # ⬇️ 下载自动选择

# now=当前使用；fixed=被固定的节点（非空即被固定）；all=组内节点
curl -s -H "Authorization: Bearer $PW" "http://127.0.0.1:9090/proxies/$G" \
  | sed 's/,/\n/g' | grep -E '"now"|"fixed"|"type"'

# 解除固定（仅 url-test / fallback 这类自动组支持，select 组会返回 400）
curl -s -X DELETE -H "Authorization: Bearer $PW" "http://127.0.0.1:9090/proxies/$G" -o /dev/null -w '%{http_code}\n'
```

面板（metacubexd）里点节点就是固定，点“自动 / 取消固定”或上面的 `DELETE` 即解除。若 `fixed` 为空而 `now` 仍是某个节点，那就是它确实延迟最低（此时要么接受，要么用下面的过滤排除它）。

### 三个容易踩的点

- **`⬇️ 下载专用` 是 select 组，永远不会自动切换。** 如果下载流量走的是它、而它指向某个单节点（或指向 `🚀 手动选择` 而不是 `⬇️ 下载自动选择`），那“自动切换”根本不会发生。要自动切换，请让它指向 `⬇️ 下载自动选择`。
- **切换只影响新连接**：已建立的连接（正在下载的任务）会继续挂在旧节点上直到自己断开，卡住的下载需要重试或重新开始。
- **瓶颈是吞吐而不是延迟时，204 探测无能为力**：想让某些节点彻底不参与下载自动选择，用 `cfg/Custom_Clash.ini` 中注释掉的那行 filter（排除名字含“日本”的节点），或改用 select 组手动指定。

## 运行开销

- 核心日志默认使用 `error`；排障时可临时切换到 `warning` 或 `info`，完成后恢复。
- 自动选择组在 `.ini` 里写的 `interval` 只对内联节点生效；本环境全是 provider 节点，实际周期是 provider 的 `health-check.interval`（OpenClash 生成 300 秒，可用 `urltest_interval_mod` 统一改短）。
- 广告拦截只保留「广告联盟 + 轻量精确广告 + 中国区补充 + 反劫持」四条小列表，不加载 EasyPrivacy / Advertising_Classical 这类十万级列表，以降低登录、统计和应用功能误杀。广告规则优先于自定义直连规则。各列表当前状态（2026-10）：

| 列表 | 条数 | 维护情况 |
| --- | --- | --- |
| ACL4SSR `BanAD`（广告联盟/关键词） | ~600 | 仍维护，但更新较慢；内容保守、无副作用 |
| AWAvenue 秋风广告规则（精确 DOMAIN） | ~965 | **更新频繁**（2026-09 仍在改），轻量、低误杀，适合移动端/家用 |
| ACL4SSR `BanEasyListChina`（中国区补充） | ~5000 | 仍维护 |
| blackmatrix7 `Hijacking`（反劫持） | ~228 | 内容稳定，基本不需要更新 |

- 想更省心可以删掉 `BanAD` 与 `BanEasyListChina` 两行、只留秋风广告规则；想更激进（更强拦截）可以把秋风那行换成 blackmatrix7 `Advertising/Advertising_Classical.yaml`（约 28 万条，含 EasyPrivacy，误杀会明显变多）。
- 不整套叠加 Loyalsoldier 的 `direct`、`proxy`、`cncidr` 等列表：现有 Geosite/GeoIP 已覆盖其主要用途。遇到漏网域名时，再从其列表按需补充到本地规则。
- 实测核心常驻内存约 120MB RSS（HWM 约 370MB），3.8GB 内存的 x86 软路由无压力；若长期运行出现内存缓慢增长，可再开 OpenClash 的「自动重启」。

## 目录结构

```
cfg/            OpenClash 订阅转换模板（.ini 入口 + 基础 YAML 模板）
cfg/overwrite/  OpenClash 原生覆写模块（替代原先的配置生成脚本）
rule/           自定义规则集（rule-provider，clash-classic 格式）
```
