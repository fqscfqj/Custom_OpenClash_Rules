#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Static regression checks for the OpenClash templates in this repository.
# Ruby standard library only: no OpenClash YAML engine, no third-party gems.
#
# Covered contracts:
# - both subscription .ini files are byte-identical and keep one [custom] section
# - unique policy groups/rules, fixed probe URL/interval, region regex samples
# - DNS bootstrap/domestic/foreign DoH constraints, fake-IP/profile/sniffer settings
# - rule target/member closure, acyclic group graph, BT port payload coverage
# - native overwrite structure: pools, fallback cleanup, provider health check
# - custom rule payload shape and duplicate YAML keys
#
# Run: ruby tests/verify_templates.rb

require 'yaml'
require 'ipaddr'

ROOT = File.expand_path('..', __dir__)
CFG_DIR = File.join(ROOT, 'cfg')
INI_FILES = [
  File.join(CFG_DIR, 'Custom_Clash.ini'),
  File.join(CFG_DIR, 'Custom_Clash_IPv6.ini')
].freeze
BASE_FILE = File.join(CFG_DIR, 'Custom_Clash_Base.yaml')
OVERWRITE_FILE = File.join(CFG_DIR, 'overwrite', 'Custom_Clash.conf')
RULE_DIR = File.join(ROOT, 'rule')

FIXED_PROBE_URL = 'https://1.1.1.1/cdn-cgi/trace'
DOMESTIC_DNS = %w[223.5.5.5 119.29.29.29].freeze
FOREIGN_DOH = %w[https://1.1.1.1/dns-query https://8.8.8.8/dns-query].freeze

EXPECTED_GROUPS = [
  '🚀 手动选择',
  '🔎 BT搜索',
  '🛑 广告拦截',
  '⬇️ 下载专用',
  '🐟 漏网之鱼',
  '🤖 AI服务',
  'Ⓜ️ 微软服务',
  '📹 YouTube',
  '🔥 DMM',
  '🔥 E-Hentai',
  '🔥 PORN',
  '🚄 网速测试',
  '♻️ 自动选择',
  '🏠 自建节点自动选择',
  '⬇️ 下载自动选择',
  '🇭🇰 香港节点',
  '🇺🇸 美国节点',
  '🇯🇵 日本节点',
  '🇸🇬 新加坡节点',
  '🇹🇼 台湾节点',
  '🇰🇷 韩国节点',
  '🇨🇦 加拿大节点',
  '🇬🇧 英国节点',
  '🇫🇷 法国节点',
  '🇩🇪 德国节点',
  '🇹🇷 土耳其节点',
  '🌐 其他地区',
  '🎯 全球直连'
].freeze

SELF_POOL = '🏠 自建节点池'
BACKUP_POOL = '🇺🇸 美国备用池'
FALLBACK_GROUPS = ['🏠 自建节点自动选择', '⬇️ 下载自动选择'].freeze
METADATA_TOKENS = %w[剩余 流量 到期 过期 套餐 官网 网址 订阅 重置 traffic expire expiration reset].freeze
METADATA_SAMPLES = ['剩余流量 10G', '流量 100G', '到期 2027-01-01', '过期', '套餐', '官网 example.com', '网址', '订阅', '重置', 'traffic 10G', 'expire 2027', 'expiration', 'reset'].freeze

REGION_CASES = {
  '🇭🇰 香港节点' => {
    positives: ['🇭🇰 香港 01', 'Hong Kong 01', 'HK-01', 'hk 01', 'HKG01', 'HKG-01'],
    boundaries: ['SHKODER 01']
  },
  '🇺🇸 美国节点' => {
    positives: ['🇺🇸 美国 01', 'United States 01', 'US 01', 'us-01', 'America 01', '洛杉矶 01', '美01', '美西01', '美东01', 'USA01', 'USA-01', '美-01', '美-MG-01', '美 01', '美_01'],
    boundaries: ['RUS 01', 'RUS01', 'AUS 01', 'AUS01', 'RUSSIA 01']
  },
  '🇯🇵 日本节点' => {
    positives: ['🇯🇵 日本 01', 'Japan 01', 'JP-01', 'jp 01', 'JPN01', 'JPN-01'],
    boundaries: ['JPEG 01']
  },
  '🇸🇬 新加坡节点' => {
    positives: ['🇸🇬 新加坡 01', 'Singapore 01', 'SG-01', 'sg 01', '狮城 01', '坡01', '坡-01', '坡 01', '坡_01', 'SGP01', 'SGP-01'],
    boundaries: ['MSG 01']
  },
  '🇹🇼 台湾节点' => {
    positives: ['🇹🇼 台湾 01', 'Taiwan 01', 'TW-01', 'tw 01', '台北01', '台01', '台-01', '台 01', '台_01', '臺灣', '臺北', '臺-01', 'TWN01', 'TWN-01'],
    boundaries: ['TWAIN 01']
  },
  '🇰🇷 韩国节点' => {
    positives: ['🇰🇷 韩国 01', 'Korea 01', 'KR-01', 'kr 01', '韩01', '韩-01', '韩 01', '韩_01', '韓01', '韓-01', 'KOR01', 'KOR-01'],
    boundaries: ['KRAKOW 01']
  },
  '🇨🇦 加拿大节点' => {
    positives: ['🇨🇦 加拿大 01', 'Canada 01', 'CA-01', 'ca 01'],
    boundaries: ['CAMERA 01']
  },
  '🇬🇧 英国节点' => {
    positives: ['🇬🇧 英国 01', 'United Kingdom 01', 'UK-01', 'GB-01', 'gb 01'],
    boundaries: ['UKRAINE 01', 'GBP 01']
  },
  '🇫🇷 法国节点' => {
    positives: ['🇫🇷 法国 01', 'France 01', 'FR-01', 'fr 01'],
    boundaries: ['FRANKFURT 01']
  },
  '🇩🇪 德国节点' => {
    positives: ['🇩🇪 德国 01', 'Germany 01', 'DE-01', 'de 01'],
    boundaries: ['DENVER 01']
  },
  '🇹🇷 土耳其节点' => {
    positives: ['🇹🇷 土耳其 01', 'Turkey 01', 'TR-01', 'tr 01'],
    boundaries: ['TRANSIT 01']
  }
}.freeze

OTHER_CASES = {
  positives: ['🇷🇺 俄罗斯 01', '🇦🇺 澳大利亚 01', 'Australia 01', '🇮🇳 印度 01', 'RUS 01', 'RUS01', 'AUS 01', 'AUS01', 'RUSSIA 01'],
  boundaries: []
}.freeze

STANDARD_FILTER_CASES = {
  '♻️ 自动选择' => ['🇺🇸 美国 01', '🇯🇵 日本 01'],
  '🏠 自建节点自动选择' => ['🏠 自建 01', '自建专用 01', '自建专享 01'],
  '⬇️ 下载自动选择' => ['⬇️ 下载专用 01', '下载专享 01']
}.freeze

# PikPak 官网/API/登录走代理；下载、播放、PCDN 与 WebDAV 端点走直连。
PIKPAK_PROXY_DOMAINS = %w[mypikpak.com mypikpak.net pickpackapp.com pikpak.io pikpak.me pikpakdrive.com].freeze
PIKPAK_DIRECT_SUFFIXES = %w[
  dav.mypikpak.com dav.mypikpak.net dl.pikpak.io
  idx.shub.mypikpak.com rp.shub.mypikpak.com hub5pr.mypikpak.com hub5emu.mypikpak.com
  hub5pnc.mypikpak.com hub5u.mypikpak.com hub.dcdn.mypikpak.com
  dlandroid.rcv.sandai.net hub5idx.v6.shub.sandai.net hub5pn.wap.sandai.net
  hub5pnc.sandai.net hub5pr.v6.phub.sandai.net hubciddata.sandai.net
].freeze
PIKPAK_DIRECT_REGEX_SAMPLES = %w[
  dl-a10b-0393.mypikpak.com dl-z01a-0053.mypikpak.net
  dl-a10b-0001.pikpak.io dl-a10b-0001.pikpak.me dl-a10b-0001.pikpakdrive.com
  vod0393-aliyun18-vip-lixian.mypikpak.com
].freeze
PIKPAK_WEB_SAMPLES = %w[
  mypikpak.com www.mypikpak.com api-drive.mypikpak.com user.mypikpak.com access.mypikpak.com
  api-drive.mypikpak.net user.mypikpak.net access.pikpak.me access.pikpakdrive.com
  pickpackapp.com pikpak.me pikpakdrive.com dav.mypikpak.com dl.pikpak.io
].freeze

ALLOWED_PAYLOAD_TYPES = %w[DOMAIN DOMAIN-SUFFIX DOMAIN-KEYWORD DOMAIN-REGEX GEOSITE IP-CIDR IP-CIDR6 DST-PORT SRC-PORT].freeze

$checks = 0

class TestFailure < StandardError; end

def ok
  $checks += 1
  true
end

def check(condition, message)
  raise TestFailure, message unless condition
  ok
end

def check_equal(expected, actual, message)
  return ok if expected == actual
  raise TestFailure, message + ': expected ' + expected.inspect + ', got ' + actual.inspect
end

def check_nil(actual, message)
  check(actual.nil?, message + ': expected nil, got ' + actual.inspect)
end

def read_text(path)
  File.read(path, mode: 'r:bom|utf-8')
end

def single_value(lines, key)
  matches = lines.select { |line| line.start_with?(key + '=') }
  check_equal(1, matches.size, 'expected exactly one ' + key + ' line')
  matches.first.delete_prefix(key + '=')
end

def parse_ini(path)
  text = read_text(path)
  lines = text.lines.map(&:chomp)
  check_equal(1, lines.count { |line| line.strip == '[custom]' }, path + ': expected one [custom] section')
  rules = []
  groups = []
  lines.each_with_index do |line, index|
    number = index + 1
    if line.start_with?('ruleset=')
      raw = line.delete_prefix('ruleset=')
      target, matcher = raw.split(',', 2)
      check(!target.to_s.empty? && !matcher.to_s.empty?, path + ':' + number.to_s + ': malformed ruleset')
      rules << { line: number, raw: raw, target: target, matcher: matcher }
    elsif line.start_with?('custom_proxy_group=')
      groups << parse_group(line, path, number)
    end
  end
  {
    path: path,
    text: text,
    lines: lines,
    rules: rules,
    groups: groups,
    base_url: single_value(lines, 'clash_rule_base')
  }
end

def parse_group(line, path, number)
  raw = line.delete_prefix('custom_proxy_group=')
  parts = raw.split('`', -1)
  check(parts.size >= 2, path + ':' + number.to_s + ': malformed custom_proxy_group')
  name = parts[0]
  type = parts[1]
  check(!name.to_s.empty? && !type.to_s.empty?, path + ':' + number.to_s + ': empty group name/type')
  group = { name: name, type: type, line: number }
  if type == 'select'
    members = []
    parts[2..].to_a.each do |part|
      if part.start_with?('[]')
        members << part[2..]
      elsif part == '.*'
        next
      else
        check(false, path + ':' + number.to_s + ': malformed select member ' + part.inspect)
      end
    end
    check(!members.empty?, path + ':' + number.to_s + ': select group without members')
    check_equal(members.uniq.size, members.size, path + ':' + number.to_s + ': duplicate group members')
    group[:members] = members
  else
    check_equal(5, parts.size, path + ':' + number.to_s + ': url-test needs name`type`filter`url`interval')
    filter = parts[2]
    url = parts[3]
    schedule = parts[4]
    check(!filter.to_s.empty? && !url.to_s.empty?, path + ':' + number.to_s + ': empty filter/url')
    interval, timeout, tolerance = parse_schedule(schedule, path, number)
    group[:filter] = filter
    group[:url] = url
    group[:schedule] = schedule
    group[:interval] = interval
    group[:timeout] = timeout
    group[:tolerance] = tolerance
  end
  group
end

def parse_schedule(value, path, number)
  fields = value.to_s.split(',', -1)
  check_equal(3, fields.size, path + ':' + number.to_s + ': schedule must be interval[,timeout][,tolerance]')
  values = fields.map { |field| field.empty? ? nil : Integer(field, exception: false) }
  fields.each_with_index do |field, index|
    if field.empty?
      check_equal(1, index, path + ':' + number.to_s + ': only the timeout field may be empty')
    else
      check(!values[index].nil?, path + ':' + number.to_s + ': invalid schedule field ' + field.inspect)
    end
  end
  values
end

def extract_section(text, section)
  lines = text.lines
  start = lines.index { |line| line.strip == '[' + section + ']' }
  check(!start.nil?, 'missing [' + section + '] section')
  body = []
  lines[(start + 1)..].to_a.each do |line|
    stripped = line.strip
    break if stripped.start_with?('[') && stripped.end_with?(']') && stripped.size > 2
    body << line
  end
  body.join
end

def duplicate_key_errors(label, text)
  errors = []
  root = Psych.parse_stream(text)
  walk = lambda do |node, path|
    case node
    when Psych::Nodes::Stream, Psych::Nodes::Document
      node.children.each { |child| walk.call(child, path) }
    when Psych::Nodes::Mapping
      seen = {}
      node.children.each_slice(2) do |key_node, value_node|
        key = key_node.respond_to?(:value) ? key_node.value : key_node.class.name
        if seen[key]
          location = path.empty? ? '<root>' : path.join('.')
          errors << label + ': duplicate YAML key ' + key.inspect + ' under ' + location
        end
        seen[key] = true
        walk.call(value_node, path + [key])
      end
    when Psych::Nodes::Sequence
      node.children.each_with_index { |child, index| walk.call(child, path + ['[' + index.to_s + ']']) }
    end
  end
  walk.call(root, [])
  errors
end

def load_yaml(path)
  text = read_text(path)
  errors = duplicate_key_errors(path, text)
  check(errors.empty?, errors.join('; '))
  YAML.safe_load(text, aliases: false)
end

def check_unique(values, label)
  duplicates = values.group_by { |value| value }.select { |_key, items| items.size > 1 }.keys
  check(duplicates.empty?, label + ' duplicated: ' + duplicates.inspect)
end

def group_by_name(groups, name)
  group = groups.find { |item| item[:name] == name }
  check(!group.nil?, 'missing group ' + name)
  group
end

def regex_for(group)
  check(group[:filter].is_a?(String) && !group[:filter].empty?, 'missing filter for ' + group[:name])
  begin
    Regexp.new(group[:filter])
  rescue RegexpError => error
    check(false, 'invalid regex for ' + group[:name] + ': ' + error.message)
  end
end

def engine_regex(value)
  check(value.is_a?(String) && value.start_with?('/') && value.end_with?('/') && value.size > 2, 'expected /regex/: ' + value.inspect)
  Regexp.new(value[1...-1])
end

def check_metadata_filter(group)
  regex = regex_for(group)
  METADATA_TOKENS.each do |token|
    check(group[:filter].include?(token), group[:name] + ': metadata token missing: ' + token)
  end
  METADATA_SAMPLES.each do |sample|
    check(!regex.match?(sample), group[:name] + ': metadata-only sample matched: ' + sample)
  end
  regex
end

def check_samples(group, positives, boundaries, metadata: true)
  regex = metadata ? check_metadata_filter(group) : regex_for(group)
  positives.each do |sample|
    check(regex.match?(sample), group[:name] + ': expected match: ' + sample)
    if metadata
      METADATA_SAMPLES.each do |suffix|
        combined = sample + ' ' + suffix
        check(!regex.match?(combined), group[:name] + ': metadata suffix matched: ' + combined)
      end
    end
  end
  boundaries.each do |sample|
    check(!regex.match?(sample), group[:name] + ': boundary sample matched: ' + sample)
  end
  regex
end

def select_by_pool(pool, candidates)
  filter = Regexp.new(pool.fetch('filter'))
  exclude = Regexp.new(pool.fetch('exclude-filter'))
  candidates.select { |candidate| filter.match?(candidate) && !exclude.match?(candidate) }
end

def check_port_range(value, source, entry)
  pieces = value.to_s.split('-', -1)
  check(pieces.size.between?(1, 2), source + ': invalid port range ' + entry)
  pieces.each do |piece|
    check(!piece.empty? && piece.each_char.all? { |char| char >= '0' && char <= '9' }, source + ': invalid port ' + entry)
  end
  ports = pieces.map { |piece| Integer(piece, 10) }
  check(ports.all? { |port| port.between?(1, 65_535) }, source + ': port out of range ' + entry)
  check(ports.size == 1 || ports[0] <= ports[1], source + ': reversed port range ' + entry)
end

def check_payload(path)
  data = load_yaml(path)
  check(data.is_a?(Hash), path + ': payload file must be a mapping')
  payload = data['payload']
  check(payload.is_a?(Array) && !payload.empty?, path + ': payload must be a non-empty array')
  check_unique(payload, path + ': duplicate payload entries')
  payload.each do |entry|
    check(entry.is_a?(String) && entry == entry.strip && !entry.empty?, path + ': payload entry must be a trimmed string')
    parts = entry.split(',', -1)
    type = parts[0]
    check(ALLOWED_PAYLOAD_TYPES.include?(type), path + ': unsupported payload type ' + entry)
    case type
    when 'DOMAIN', 'DOMAIN-SUFFIX', 'DOMAIN-KEYWORD'
      check_equal(2, parts.size, path + ': malformed domain rule ' + entry)
      value = parts[1]
      check(!value.empty? && !value.include?(' ') && !value.start_with?('.') && !value.end_with?('.'), path + ': malformed domain value ' + entry)
    when 'DOMAIN-REGEX'
      check_equal(2, parts.size, path + ': malformed domain regex rule ' + entry)
      pattern = parts[1]
      check(!pattern.empty? && !pattern.include?(' '), path + ': malformed domain regex value ' + entry)
      begin
        Regexp.new(pattern)
      rescue RegexpError => error
        check(false, path + ': invalid domain regex ' + entry + ': ' + error.message)
      end
    when 'GEOSITE'
      check_equal(2, parts.size, path + ': malformed GEOSITE rule ' + entry)
      check(!parts[1].empty? && !parts[1].include?(' '), path + ': malformed GEOSITE value ' + entry)
    when 'IP-CIDR', 'IP-CIDR6'
      check(parts.size.between?(2, 3), path + ': malformed IP rule ' + entry)
      begin
        address = IPAddr.new(parts[1])
      rescue StandardError
        check(false, path + ': invalid IP/CIDR ' + entry)
      end
      expected_v4 = type == 'IP-CIDR'
      check(address.ipv4? == expected_v4, path + ': wrong address family ' + entry)
      check(parts[2].nil? || parts[2] == 'no-resolve', path + ': unexpected IP rule option ' + entry)
    when 'DST-PORT', 'SRC-PORT'
      check_equal(2, parts.size, path + ': malformed port rule ' + entry)
      check_port_range(parts[1], path, entry)
    end
  end
  payload
end

def check_acyclic(graph)
  visiting = {}
  visited = {}
  visit = lambda do |node, stack|
    return if visited[node]
    check(!visiting[node], 'group cycle: ' + (stack + [node]).join(' -> '))
    visiting[node] = true
    graph.fetch(node, []).each { |child| visit.call(child, stack + [node]) }
    visiting.delete(node)
    visited[node] = true
  end
  graph.each_key { |node| visit.call(node, []) }
end

# ---------------------------------------------------------------------------
# 1. Both subscription entry points and their fixed group/rule inventory.
# ---------------------------------------------------------------------------
check_equal(File.binread(INI_FILES[0]), File.binread(INI_FILES[1]), 'the two .ini files must be byte-identical')
ini = parse_ini(INI_FILES[0])
ini_names = ini[:groups].map { |group| group[:name] }
check_unique(ini_names, 'policy group names')
check_equal(EXPECTED_GROUPS, ini_names, 'policy group inventory/order changed')
check_unique(ini[:rules].map { |rule| rule[:raw] }, 'duplicate ruleset lines')
check_equal(51, ini[:rules].size, 'unexpected ruleset count')
check(ini[:base_url].end_with?('/cfg/Custom_Clash_Base.yaml'), 'clash_rule_base must point at the local base template')

# ---------------------------------------------------------------------------
# 2. Fixed probe, download default, region samples and metadata filtering.
# ---------------------------------------------------------------------------
url_test_groups = ini[:groups].select { |group| group[:type] == 'url-test' }
check_equal(15, url_test_groups.size, 'unexpected url-test group count')
url_test_groups.each do |group|
  check_equal(FIXED_PROBE_URL, group[:url], group[:name] + ': probe URL must be fixed')
  check_equal(300, group[:interval], group[:name] + ': probe interval must be 300s')
  check_nil(group[:timeout], group[:name] + ': timeout must stay unset in the .ini schedule')
  expected_tolerance = group[:name] == '⬇️ 下载自动选择' ? 20 : 50
  check_equal(expected_tolerance, group[:tolerance], group[:name] + ': tolerance changed')
end

download_group = group_by_name(ini[:groups], '⬇️ 下载专用')
check_equal('⬇️ 下载自动选择', download_group[:members].first, 'download group must default to the download auto group first')

STANDARD_FILTER_CASES.each do |name, positives|
  group = group_by_name(ini[:groups], name)
  check_samples(group, positives, [], metadata: true)
end
check(!regex_for(group_by_name(ini[:groups], '♻️ 自动选择')).match?('⬇️ 下载专用 01'), 'auto group must exclude download-only nodes')
check(!regex_for(group_by_name(ini[:groups], '🏠 自建节点自动选择')).match?('🇺🇸 美国 01'), 'self-built group must exclude US nodes')
check(!regex_for(group_by_name(ini[:groups], '⬇️ 下载自动选择')).match?('🇺🇸 美国 01'), 'download group must exclude US nodes')

region_regexes = {}
REGION_CASES.each do |name, cases|
  group = group_by_name(ini[:groups], name)
  region_regexes[name] = check_samples(group, cases[:positives], cases[:boundaries], metadata: true)
end
all_region_samples = REGION_CASES.values.flat_map { |cases| cases[:positives] }
REGION_CASES.each do |name, cases|
  regex = region_regexes[name]
  (all_region_samples - cases[:positives]).each do |sample|
    check(!regex.match?(sample), name + ': should not match another region sample ' + sample)
  end
end

other_group = group_by_name(ini[:groups], '🌐 其他地区')
other_regex = check_samples(other_group, OTHER_CASES[:positives], OTHER_CASES[:boundaries], metadata: true)
all_region_samples.each do |sample|
  check(!other_regex.match?(sample), '其他地区 must exclude region sample ' + sample)
end

METADATA_TOKENS.each do |token|
  STANDARD_FILTER_CASES.keys.each do |name|
    check(group_by_name(ini[:groups], name)[:filter].include?(token), name + ': metadata token missing: ' + token)
  end
end

# ---------------------------------------------------------------------------
# 3. Base DNS, fake-IP, profile and sniffer constraints.
# ---------------------------------------------------------------------------
base = load_yaml(BASE_FILE)
dns = base.fetch('dns')
check_equal(false, base['ipv6'], 'base top-level ipv6 must stay false for UCI control')
check_equal(false, dns['ipv6'], 'base dns.ipv6 must stay false for UCI control')
check_equal('fake-ip', dns['enhanced-mode'], 'fake-IP mode changed')
check_equal('198.18.0.1/16', dns['fake-ip-range'], 'fake-IP range changed')
check(!dns.key?('fake-ip-range6'), 'base must not define dns.fake-ip-range6')
check_equal('blacklist', dns['fake-ip-filter-mode'], 'fake-ip-filter mode changed')
check_equal(false, dns['prefer-h3'], 'prefer-h3 must stay disabled')
check_equal({ 'store-selected' => true, 'store-fake-ip' => true }, base['profile'], 'profile persistence changed')

check_equal(DOMESTIC_DNS, dns['default-nameserver'], 'default-nameserver must bootstrap with domestic DNS')
check_equal(DOMESTIC_DNS, dns['proxy-server-nameserver'], 'proxy-server-nameserver must bootstrap with domestic DNS')
check_equal(DOMESTIC_DNS, dns['direct-nameserver'], 'direct-nameserver must use domestic DNS')
check_equal(true, dns['direct-nameserver-follow-policy'], 'direct-nameserver must follow nameserver-policy')
check_equal(FOREIGN_DOH, dns['nameserver'], 'foreign DoH fallback changed')

fake_ip_filter = dns.fetch('fake-ip-filter')
['geosite:cn', 'geosite:private', '+.xn--ngstr-lra8j.com'].each do |entry|
  check(fake_ip_filter.include?(entry), 'fake-ip-filter missing ' + entry)
end
policy = dns.fetch('nameserver-policy')
['+.lan', '+.home.arpa', 'geosite:private'].each do |key|
  check_equal(['127.0.0.1:53'], policy[key], key + ' must resolve through dnsmasq')
end
['geosite:cn', 'geosite:microsoft', 'geosite:apple', '+.xn--ngstr-lra8j.com'].each do |key|
  check_equal(DOMESTIC_DNS, policy[key], key + ' must use domestic DNS')
end
['geosite:google', 'geosite:github', 'geosite:category-ai-!cn', 'geosite:gfw', 'geosite:geolocation-!cn'].each do |key|
  check_equal(FOREIGN_DOH, policy[key], key + ' foreign DoH changed')
end

sniffer = base.fetch('sniffer')
check_equal(false, sniffer['override-destination'], 'sniffer must not rewrite destinations globally')
tls_sniff = sniffer.fetch('sniff').fetch('TLS')
check(!tls_sniff['override-destination'], 'TLS sniffing must not override the destination')
check_equal([443, 8443], tls_sniff['ports'], 'TLS sniff ports changed')
check_equal(true, sniffer.fetch('sniff').fetch('HTTP')['override-destination'], 'HTTP sniffing override changed')

# ---------------------------------------------------------------------------
# 4. Rule ordering, target/member closure and BT port coverage.
# ---------------------------------------------------------------------------
def rule_position(rules, target, token)
  index = rules.index { |rule| rule[:target] == target && rule[:matcher].include?(token) }
  check(!index.nil?, 'missing rule ' + target + ' / ' + token)
  index
end

anchors = [
  ['🎯 全球直连', 'GEOSITE,private'],
  ['🎯 全球直连', 'GEOIP,private'],
  ['🎯 全球直连', 'xn--ngstr-lra8j.com'],
  ['🚀 手动选择', 'GEOSITE,google-play'],
  ['🔎 BT搜索', 'BT_Search.yaml'],
  ['🛑 广告拦截', 'Adobe_AntiPiracy.yaml'],
  ['🛑 广告拦截', 'BanAD.yaml'],
  ['🎯 全球直连', 'Custom_Direct_Domain.yaml'],
  ['🎯 全球直连', 'Custom_Direct_Classical_IP.yaml'],
  ['⬇️ 下载专用', 'Download.yaml'],
  ['🤖 AI服务', 'category-ai-!cn'],
  ['🤖 AI服务', 'global-ai-api.yaml'],
  ['🚀 手动选择', 'GEOSITE,github'],
  ['Ⓜ️ 微软服务', 'GEOSITE,microsoft'],
  ['📹 YouTube', 'GEOSITE,youtube'],
  ['🎯 全球直连', 'category-games@cn'],
  ['🚀 手动选择', 'Steam_Page_Proxy.yaml'],
  ['🎯 全球直连', 'Steam_CDN_Direct.yaml'],
  ['🎯 全球直连', 'GEOSITE,cn'],
  ['🎯 全球直连', 'GEOIP,cn'],
  ['🚀 手动选择', 'category-communication'],
  ['🚀 手动选择', 'DST-PORT,53'],
  ['🚀 手动选择', 'DST-PORT,784'],
  ['🚀 手动选择', 'DST-PORT,853'],
  ['🚀 手动选择', 'DST-PORT,8853'],
  ['🎯 全球直连', 'Custom_Port_Direct.yaml'],
  ['🐟 漏网之鱼', 'FINAL']
]
positions = anchors.map { |target, token| rule_position(ini[:rules], target, token) }
check_equal(positions.sort, positions, 'critical rule order changed')
check_equal(positions.uniq.size, positions.size, 'critical rule anchors are not distinct')
check_equal('[]FINAL', ini[:rules].last[:matcher], 'FINAL must remain the last rule')
check_equal('🐟 漏网之鱼', ini[:rules].last[:target], 'FINAL target changed')

final_names = ini_names + [SELF_POOL, BACKUP_POOL]
check_unique(final_names, 'final policy group names')
ini[:rules].each do |rule|
  check(final_names.include?(rule[:target]), 'rule target is undefined: ' + rule[:target])
end
ini[:groups].each do |group|
  next unless group[:type] == 'select'
  group[:members].each do |member|
    check(final_names.include?(member) || %w[DIRECT REJECT].include?(member), group[:name] + ': undefined member ' + member)
  end
end

graph = {}
final_names.each { |name| graph[name] = [] }
ini[:groups].each do |group|
  next unless group[:type] == 'select'
  graph[group[:name]] = group[:members].select { |member| final_names.include?(member) }
end
{ '🏠 自建节点自动选择' => SELF_POOL, '⬇️ 下载自动选择' => BACKUP_POOL }.each do |group_name, pool|
  graph[group_name] << pool
end
check_acyclic(graph)

local_rule_refs = []
ini[:rules].each do |rule|
  next unless rule[:matcher].start_with?('clash-classic:')
  url = rule[:matcher].delete_prefix('clash-classic:').split(',').first
  next unless url.include?('/Custom_OpenClash_Rules/')
  local_rule_refs << url.split('/').last
end
local_rule_refs.uniq!
payload_files = Dir.glob(File.join(RULE_DIR, '*.yaml')).map { |path| File.basename(path) }.sort
check_equal([], local_rule_refs - payload_files, 'rules reference missing local payload files')
check_equal([], payload_files - local_rule_refs, 'unreferenced local payload files exist')
payloads = {}
payload_files.each { |name| payloads[name] = check_payload(File.join(RULE_DIR, name)) }

direct_domains = payloads.fetch('Custom_Direct_Domain.yaml')
proxy_domains = payloads.fetch('Custom_Proxy_Domain.yaml')
PIKPAK_PROXY_DOMAINS.each do |domain|
  check(proxy_domains.include?('DOMAIN-SUFFIX,' + domain), 'PikPak web domain must stay on the proxy ruleset: ' + domain)
  check(!direct_domains.include?('DOMAIN-SUFFIX,' + domain), 'PikPak web suffix must not be direct: ' + domain)
end
PIKPAK_DIRECT_SUFFIXES.each do |domain|
  check(direct_domains.include?('DOMAIN-SUFFIX,' + domain), 'PikPak download endpoint must stay direct: ' + domain)
end
pikpak_download_regexes = direct_domains.select { |entry| entry.start_with?('DOMAIN-REGEX,') }
                                              .map { |entry| Regexp.new(entry.delete_prefix('DOMAIN-REGEX,')) }
check_equal(2, pikpak_download_regexes.size, 'unexpected PikPak download regex count')
PIKPAK_DIRECT_REGEX_SAMPLES.each do |sample|
  check(pikpak_download_regexes.any? { |regex| regex.match?(sample) }, 'PikPak download host must match direct regex: ' + sample)
end
PIKPAK_WEB_SAMPLES.each do |sample|
  check(pikpak_download_regexes.none? { |regex| regex.match?(sample) }, 'PikPak web host must not match direct regex: ' + sample)
end
check(rule_position(ini[:rules], '🎯 全球直连', 'Custom_Direct_Domain.yaml') <
      rule_position(ini[:rules], '🚀 手动选择', 'Custom_Proxy_Domain.yaml'),
      'PikPak download exceptions must be matched before the proxy web suffixes')

port_payload = payloads.fetch('Custom_Port_Direct.yaml')
ranges = port_payload.select { |entry| entry.start_with?('DST-PORT,') }.map do |entry|
  bounds = entry.delete_prefix('DST-PORT,').split('-', -1).map { |value| Integer(value, 10) }
  bounds.size == 1 ? [bounds[0], bounds[0]] : bounds
end
covered = Array.new(65_536, false)
ranges.each { |first, last| (first..last).each { |port| covered[port] = true } }
excluded_ports = (1..65_535).reject { |port| covered[port] }
check_equal([53, 80, 443, 784, 853, 5353, 8853], excluded_ports, 'BT direct port payload must leave only 53/80/443/784/853/5353/8853 out')

# ---------------------------------------------------------------------------
# 5. Native overwrite module structure and the auxiliary pools.
# ---------------------------------------------------------------------------
overwrite_text = read_text(OVERWRITE_FILE)
overwrite_yaml = extract_section(overwrite_text, 'YAML')
overwrite_errors = duplicate_key_errors(OVERWRITE_FILE, overwrite_yaml)
check(overwrite_errors.empty?, overwrite_errors.join('; '))
overwrite = YAML.safe_load(overwrite_yaml, aliases: false)
check(overwrite.is_a?(Hash), 'overwrite [YAML] must be a mapping')
check_equal(nil, overwrite.fetch('dns').fetch('fake-ip-range6-'), 'overwrite must delete dns.fake-ip-range6')

pools = overwrite.fetch('proxy-groups+')
check_equal([SELF_POOL, BACKUP_POOL], pools.map { |pool| pool['name'] }, 'overwrite must add exactly the two auxiliary pools')
pools.each do |pool|
  check_equal('url-test', pool['type'], pool['name'] + ': type changed')
  check_equal(true, pool['include-all'], pool['name'] + ': include-all must be true')
  check(!pool.key?('include-all-providers'), pool['name'] + ': include-all-providers must not be used')
  check_equal(true, pool['hidden'], pool['name'] + ': pool must be hidden')
  check_equal(FIXED_PROBE_URL, pool['url'], pool['name'] + ': probe URL changed')
  check_equal(300, pool['interval'], pool['name'] + ': probe interval changed')
  check_equal(50, pool['tolerance'], pool['name'] + ': tolerance changed')
  check_equal(2, pool['max-failed-times'], pool['name'] + ': max-failed-times changed')
  check_equal(false, pool['lazy'], pool['name'] + ': lazy must be false')
  check_equal(3000, pool['timeout'], pool['name'] + ': timeout must be 3000')
  check_equal(200, pool['expected-status'], pool['name'] + ': expected-status must be 200')
  check_equal('REJECT', pool['empty-fallback'], pool['name'] + ': empty-fallback must be REJECT')
end
self_pool, backup_pool = pools
check_equal([SELF_POOL, BACKUP_POOL], [self_pool['name'], backup_pool['name']], 'pool order changed')
check(backup_pool['exclude-filter'].include?('自建'), 'backup pool must exclude self-built nodes')
check(backup_pool['exclude-filter'].include?('到期'), 'backup pool must exclude expiry/info nodes')

backup_candidates = [
  '🇺🇸 美国 01',
  'US 01',
  'United States 02',
  '美01',
  '美西01',
  'USA01',
  '美-01',
  '美-MG-01',
  '🇺🇸 美国 剩余流量 50G',
  '🇺🇸 美国 到期 2027',
  '🇺🇸 美国 官网 example.com',
  '🇺🇸 美国 自建专享',
  'RUS 01',
  'AUS 01',
  'RUSSIA 01',
  'HKG01',
  '台北01',
  '台-01',
  '臺灣',
  '臺北',
  '韩01',
  '韩-01',
  '坡01',
  '坡-01',
  '🇭🇰 香港 01',
  '🇷🇺 俄罗斯 01'
]
check_equal(['🇺🇸 美国 01', 'US 01', 'United States 02', '美01', '美西01', 'USA01', '美-01', '美-MG-01'], select_by_pool(backup_pool, backup_candidates), 'US pool must keep real US nodes only')
check_equal(['🏠 自建 01', '自建专用 02'], select_by_pool(self_pool, ['🏠 自建 01', '自建专用 02', '🏠 自建 剩余流量', '🇺🇸 美国 01']), 'self pool must keep self-built nodes only')

fallback_update = overwrite.fetch('proxy-groups*')
fallback_where = fallback_update.fetch('where')
fallback_set = fallback_update.fetch('set')
fallback_names = engine_regex(fallback_where.fetch('name'))
check_equal(FALLBACK_GROUPS, ini_names.select { |name| fallback_names.match?(name) }, 'fallback group selector changed')
check_equal('fallback', fallback_set['type'], 'fallback type changed')
check_equal([SELF_POOL, BACKUP_POOL], fallback_set['proxies!'], 'fallback proxy order changed')
check_equal(120, fallback_set['interval'], 'fallback interval changed')
check_equal(3000, fallback_set['timeout'], 'fallback timeout changed')
check_equal(200, fallback_set['expected-status'], 'fallback expected-status changed')
check_equal('REJECT', fallback_set['empty-fallback'], 'fallback empty-fallback changed')
%w[use- filter- tolerance- include-all- include-all-proxies- include-all-providers- exclude-filter- exclude-type-].each do |key|
  check(fallback_set.key?(key) && fallback_set[key].nil?, 'fallback must delete old field ' + key)
end

generic_update = overwrite.fetch('<proxy-groups>*')
check_equal('url-test', generic_update.fetch('where').fetch('type'), 'generic batch must target url-test groups')
generic_set = generic_update.fetch('set')
check_equal(['DIRECT', 'COMPATIBLE'], generic_set['proxies-'], 'generic url-test update must remove DIRECT/COMPATIBLE placeholders')
check_equal(['REJECT'], generic_set['proxies+'], 'generic url-test update must append REJECT after placeholder cleanup')
check(generic_set.keys.index('proxies-') < generic_set.keys.index('proxies+'), 'generic update must remove placeholders before appending REJECT')
check(!generic_set.key?('proxies'), 'generic url-test update must not replace real inline proxies')
%w[filter filter- exclude-filter exclude-filter- include-all include-all- include-all-proxies include-all-proxies- include-all-providers include-all-providers- exclude-type exclude-type-].each do |key|
  check(!generic_set.key?(key), 'generic url-test update must not overwrite ' + key)
end
check_equal(FIXED_PROBE_URL, generic_set['url'], 'generic url-test probe URL changed')
check_equal(2, generic_set['max-failed-times'], 'generic max-failed-times changed')
check_equal(false, generic_set['lazy'], 'generic lazy must be false')
check_equal(3000, generic_set['timeout'], 'generic timeout changed')
check_equal(200, generic_set['expected-status'], 'generic expected-status changed')
check_equal('REJECT', generic_set['empty-fallback'], 'generic empty-fallback changed')

provider_update = overwrite.fetch('proxy-providers*')
provider_where = provider_update.fetch('where')
provider_set = provider_update.fetch('set')
provider_key_regex = engine_regex(provider_where.fetch('key'))
check(provider_key_regex.match?('test') && !provider_key_regex.match?(''), 'provider selector must match every non-empty provider name')
health_check = provider_set.fetch('health-check')
check_equal(true, health_check['enable'], 'provider health check must be enabled')
check_equal(FIXED_PROBE_URL, health_check['url'], 'provider probe URL changed')
check_equal(200, health_check['expected-status'], 'provider expected-status changed')
check_equal(3000, health_check['timeout'], 'provider timeout changed')
check_equal(false, health_check['lazy'], 'provider lazy must be false')
check(!health_check.key?('interval'), 'provider overwrite must preserve the original interval')
check_equal(false, provider_set.fetch('override').fetch('skip-cert-verify'), 'provider must verify TLS certificates')

puts 'PASS: static templates and overwrite contract (' + $checks.to_s + ' checks)'
