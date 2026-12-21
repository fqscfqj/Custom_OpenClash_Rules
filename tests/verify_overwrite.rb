#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Native OpenClash overwrite regression test.
# Usage: ruby tests/verify_overwrite.rb <openclash YAML.rb> <overwrite module>
#
# The first argument is the real OpenClash YAML engine; this test never fakes it.
# It applies the module's [YAML] block to a representative generated config and
# checks failover order, pool isolation, old-field cleanup, provider health
# checks, status probes, TLS verification, first-run/idempotence behaviour.

require 'yaml'

engine_path = ARGV.fetch(0) { abort 'usage: ruby verify_overwrite.rb <openclash YAML.rb> <overwrite module>' }
module_path = ARGV.fetch(1) { abort 'usage: ruby verify_overwrite.rb <openclash YAML.rb> <overwrite module>' }
require File.expand_path(engine_path)

FIXED = 'https://1.1.1.1/cdn-cgi/trace'
POOLS = ['🏠 自建节点池', '🇺🇸 美国备用池'].freeze
FALLBACK_NAMES = ['🏠 自建节点自动选择', '⬇️ 下载自动选择'].freeze
OLD_KEYS = %w[use filter tolerance include-all include-all-proxies include-all-providers exclude-filter exclude-type].freeze

def check(condition, message)
  raise message unless condition
end

def check_equal(expected, actual, message)
  return if expected == actual
  raise message + ': expected ' + expected.inspect + ', got ' + actual.inspect
end

def yaml_block(path)
  lines = File.read(path, mode: 'r:bom|utf-8').lines
  start = lines.index { |line| line.strip == '[YAML]' }
  raise 'missing [YAML] section in ' + path if start.nil?
  body = []
  lines[(start + 1)..].to_a.each do |line|
    stripped = line.strip
    break if stripped.start_with?('[') && stripped.end_with?(']') && stripped.size > 2
    body << line
  end
  body.join
end

def deep_copy(value)
  Marshal.load(Marshal.dump(value))
end

def select_by_pool(pool, candidates)
  filter = Regexp.new(pool.fetch('filter'))
  exclude = Regexp.new(pool.fetch('exclude-filter'))
  candidates.select { |candidate| filter.match?(candidate) && !exclude.match?(candidate) }
end

def group_map(groups)
  map = groups.to_h { |group| [group.fetch('name'), group] }
  check_equal(groups.size, map.size, 'duplicate group names in result')
  map
end

override = YAML.load(yaml_block(module_path))
check(override.is_a?(Hash), 'override [YAML] must parse to a Hash')

def build_legacy_base
  {
    'dns' => { 'ipv6' => true, 'fake-ip-range6' => 'fd00::/112', 'fake-ip-filter' => ['geosite:cn'] },
    'proxy-groups' => [
      {
        'name' => '♻️ 自动选择', 'type' => 'url-test',
        'use' => ['test'], 'filter' => 'old-auto', 'tolerance' => 50,
        'url' => 'https://old.example/auto', 'interval' => 300
      },
      {
        'name' => '🏠 自建节点自动选择', 'type' => 'url-test',
        'use' => ['test'], 'filter' => '自建', 'tolerance' => 50,
        'include-all-providers' => true, 'url' => 'https://old.example/self',
        'interval' => 300, 'max-failed-times' => 1
      },
      {
        'name' => '⬇️ 下载自动选择', 'type' => 'url-test',
        'use' => ['test'], 'filter' => '下载', 'tolerance' => 20,
        'include-all-proxies' => true, 'url' => 'https://old.example/download',
        'interval' => 300
      },
      {
        'name' => '🇭🇰 香港节点', 'type' => 'url-test',
        'use' => ['test'], 'filter' => '香港', 'tolerance' => 50,
        'exclude-filter' => 'old-exclude', 'exclude-type' => 'old-type',
        'url' => 'https://old.example/hk', 'interval' => 300
      },
      {
        'name' => '🇺🇸 美国节点', 'type' => 'url-test',
        'use' => ['test'], 'filter' => '美国', 'tolerance' => 50,
        'url' => 'https://old.example/us', 'interval' => 300
      },
      {
        'name' => '🇸🇬 新加坡节点', 'type' => 'url-test', 'interval' => 300,
        'proxies' => ['DIRECT', 'COMPATIBLE']
      },
      {
        'name' => '🇹🇼 台湾节点', 'type' => 'url-test', 'interval' => 300,
        'proxies' => ['inline-tw-01', 'inline-tw-02']
      },
      {
        'name' => '🤖 AI服务', 'type' => 'select',
        'proxies' => ['🏠 自建节点自动选择', '🇺🇸 美国节点']
      }
    ],
    'proxy-providers' => {
      'test' => {
        'type' => 'file', 'path' => './test.yaml', 'filter' => 'keep-filter',
        'override' => { 'udp' => true, 'skip-cert-verify' => true, 'custom' => 'keep' },
        'health-check' => {
          'enable' => false, 'interval' => 300, 'url' => 'https://old.example/probe',
          'lazy' => true, 'custom' => 'keep'
        },
        'custom-provider' => 'keep'
      },
      'slow' => {
        'type' => 'file', 'path' => './slow.yaml',
        'override' => { 'udp' => false },
        'health-check' => { 'enable' => true, 'interval' => 180, 'url' => 'https://old.example/slow' }
      },
      'bare' => { 'type' => 'file', 'path' => './bare.yaml' }
    },
    'proxies' => [
      { 'name' => 'inline-keep', 'type' => 'ss', 'server' => 'example.com', 'port' => 8388, 'cipher' => 'aes-128-gcm', 'password' => 'secret' }
    ],
    'rules' => ['DOMAIN-SUFFIX,example.com,DIRECT', 'MATCH,🤖 AI服务']
  }
end

base = build_legacy_base
result = YAML.overwrite(deep_copy(base), override)
groups = group_map(result.fetch('proxy-groups'))

check(!result.fetch('dns').key?('fake-ip-range6'), 'fake-ip-range6 survived')
check_equal(true, result.fetch('dns')['ipv6'], 'unrelated DNS settings must be preserved')

FALLBACK_NAMES.each do |name|
  group = groups.fetch(name)
  check_equal('fallback', group['type'], name + ': type must become fallback')
  OLD_KEYS.each do |key|
    check(!group.key?(key), name + ': old field survived: ' + key)
  end
  check_equal(POOLS, group['proxies'], name + ': failover order changed')
  check_equal(FIXED, group['url'], name + ': probe URL changed')
  check_equal(120, group['interval'], name + ': fallback interval changed')
  check_equal(2, group['max-failed-times'], name + ': max-failed-times changed')
  check_equal(false, group['lazy'], name + ': lazy checks must be disabled')
  check_equal(3000, group['timeout'], name + ': timeout must be 3000ms')
  check_equal(200, group['expected-status'], name + ': status probe must be 200')
  check_equal('REJECT', group['empty-fallback'], name + ': empty group must reject')
end

POOLS.each do |name|
  pool = groups.fetch(name)
  check_equal('url-test', pool['type'], name + ': type changed')
  check_equal(true, pool['include-all'], name + ': include-all must be true')
  check(!pool.key?('include-all-providers'), name + ': include-all-providers must not be used')
  check_equal(true, pool['hidden'], name + ': pool must be hidden')
  check_equal(FIXED, pool['url'], name + ': probe URL changed')
  check_equal(300, pool['interval'], name + ': provider pool interval changed')
  check_equal(50, pool['tolerance'], name + ': tolerance changed')
  check_equal(2, pool['max-failed-times'], name + ': max-failed-times changed')
  check_equal(false, pool['lazy'], name + ': lazy checks must be disabled')
  check_equal(3000, pool['timeout'], name + ': timeout must be 3000ms')
  check_equal(200, pool['expected-status'], name + ': status probe must be 200')
  check_equal('REJECT', pool['empty-fallback'], name + ': empty pool must reject')
end

self_pool = groups.fetch(POOLS[0])
backup_pool = groups.fetch(POOLS[1])
check(backup_pool['exclude-filter'].include?('自建'), 'backup pool must exclude self-built nodes')
check(backup_pool['exclude-filter'].include?('到期'), 'backup pool must exclude info nodes')
check_equal(
  ['🇺🇸 美国 01', 'US 01', 'United States 02', '美01', '美西01', 'USA01', '美-01', '美-MG-01'],
  select_by_pool(backup_pool, [
    '🇺🇸 美国 01', 'US 01', 'United States 02', '美01', '美西01', 'USA01', '美-01', '美-MG-01',
    '🇺🇸 美国 剩余流量 50G', '🇺🇸 美国 到期 2027', '🇺🇸 美国 官网', '🇺🇸 美国 自建专享',
    'RUS 01', 'AUS 01', 'RUSSIA 01', 'HKG01', '台北01', '台-01', '臺灣', '臺北', '韩01', '韩-01', '坡01', '坡-01', '🇭🇰 香港 01'
  ]),
  'US backup pool must keep real US nodes only'
)
check_equal(
  ['🏠 自建 01', '自建专用 02'],
  select_by_pool(self_pool, ['🏠 自建 01', '自建专用 02', '🏠 自建 剩余流量', '🇺🇸 美国 01']),
  'self pool must keep self-built nodes only'
)

generic_set = override.fetch('<proxy-groups>*').fetch('set')
check_equal(['DIRECT', 'COMPATIBLE'], generic_set['proxies-'], 'generic url-test update must remove DIRECT/COMPATIBLE placeholders')
check_equal(['REJECT'], generic_set['proxies+'], 'generic url-test update must append REJECT after placeholder cleanup')
check(generic_set.keys.index('proxies-') < generic_set.keys.index('proxies+'), 'generic update must remove placeholders before appending REJECT')
check(!generic_set.key?('proxies'), 'generic url-test update must not replace real inline proxies')
%w[filter filter- exclude-filter exclude-filter- include-all include-all- include-all-proxies include-all-proxies- include-all-providers include-all-providers- exclude-type exclude-type-].each do |key|
  check(!generic_set.key?(key), 'generic url-test update must not overwrite ' + key)
end
check_equal('old-exclude', groups.fetch('🇭🇰 香港节点')['exclude-filter'], 'generic update overwrote an existing exclude-filter')
check_equal('old-type', groups.fetch('🇭🇰 香港节点')['exclude-type'], 'generic update overwrote an existing exclude-type')
check_equal(['test'], groups.fetch('🇭🇰 香港节点')['use'], 'generic update removed provider use')

url_test_groups = result.fetch('proxy-groups').select { |group| group['type'] == 'url-test' }
check_equal(7, url_test_groups.size, 'unexpected url-test group count after overwrite')
url_test_groups.each do |group|
  check_equal(FIXED, group['url'], group['name'] + ': probe URL changed')
  check_equal(300, group['interval'], group['name'] + ': url-test interval must stay 300s')
  check_equal(2, group['max-failed-times'], group['name'] + ': max-failed-times changed')
  check_equal(false, group['lazy'], group['name'] + ': lazy checks must be disabled')
  check_equal(3000, group['timeout'], group['name'] + ': timeout must be 3000ms')
  check_equal(200, group['expected-status'], group['name'] + ': status probe must be 200')
  check_equal('REJECT', group['empty-fallback'], group['name'] + ': empty group must reject')
end

empty_region = groups.fetch('🇸🇬 新加坡节点')
check_equal(['REJECT'], empty_region.fetch('proxies'), 'empty inline region must become a REJECT-only group')
check_equal('REJECT', empty_region['empty-fallback'], 'empty inline region must keep empty-fallback REJECT')
real_inline = groups.fetch('🇹🇼 台湾节点')
check_equal(['inline-tw-01', 'inline-tw-02', 'REJECT'], real_inline['proxies'], 'real inline proxies must survive and get the REJECT placeholder')

provider = result.fetch('proxy-providers').fetch('test')
check_equal('file', provider['type'], 'provider type changed')
check_equal('./test.yaml', provider['path'], 'provider path changed')
check_equal('keep-filter', provider['filter'], 'provider filter changed')
check_equal('keep', provider['custom-provider'], 'provider custom field changed')
check_equal(true, provider.fetch('override')['udp'], 'provider UDP setting changed')
check_equal('keep', provider.fetch('override')['custom'], 'provider override custom field changed')
check_equal(false, provider.fetch('override')['skip-cert-verify'], 'provider must verify TLS certificates')
health = provider.fetch('health-check')
check_equal(true, health['enable'], 'provider health check must be enabled')
check_equal(300, health['interval'], 'provider interval must be preserved')
check_equal(FIXED, health['url'], 'provider probe URL changed')
check_equal(200, health['expected-status'], 'provider status probe changed')
check_equal(3000, health['timeout'], 'provider timeout changed')
check_equal(false, health['lazy'], 'provider lazy checks must be disabled')
check_equal('keep', health['custom'], 'provider health-check custom field changed')

slow = result.fetch('proxy-providers').fetch('slow')
check_equal(180, slow.fetch('health-check')['interval'], 'custom provider interval must be preserved')
check_equal(false, slow.fetch('override')['skip-cert-verify'], 'custom provider TLS verification changed')
check_equal(false, slow.fetch('override')['udp'], 'custom provider UDP setting changed')
bare = result.fetch('proxy-providers').fetch('bare')
check_equal(true, bare.fetch('health-check')['enable'], 'bare provider health check must be added')
check_equal(FIXED, bare.fetch('health-check')['url'], 'bare provider probe URL changed')
check(!bare.fetch('health-check').key?('interval'), 'bare provider interval must stay absent')
check_equal(false, bare.fetch('override')['skip-cert-verify'], 'bare provider TLS verification must be added')

ai_name = '🤖 AI服务'
check_equal(base.fetch('proxy-groups').find { |group| group['name'] == ai_name }, groups.fetch(ai_name), 'AI select group changed')
check_equal(base['rules'], result['rules'], 'rules changed')
check_equal(base['proxies'], result['proxies'], 'inline proxies changed')

second = YAML.overwrite(deep_copy(result), override)
check_equal(result, second, 'overwrite is not idempotent')

normal_base = {
  'dns' => { 'ipv6' => true },
  'proxy-groups' => FALLBACK_NAMES.map do |name|
    { 'name' => name, 'type' => 'url-test', 'url' => FIXED, 'interval' => 300 }
  end,
  'proxy-providers' => {},
  'rules' => []
}
normal = YAML.overwrite(deep_copy(normal_base), override)
normal_groups = group_map(normal.fetch('proxy-groups'))
FALLBACK_NAMES.each do |name|
  group = normal_groups.fetch(name)
  check_equal('fallback', group['type'], name + ': clean config was not converted to fallback')
  check_equal(POOLS, group['proxies'], name + ': clean config failover order changed')
end
check_equal(4, normal.fetch('proxy-groups').size, 'clean config pool injection changed')

puts 'PASS: native overwrite, failover order, pool isolation, old-field cleanup, provider health/TLS, idempotence'
