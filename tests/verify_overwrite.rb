#!/usr/bin/env ruby
require 'yaml'
require ARGV.fetch(0)

module_path = ARGV.fetch(1)
text = File.read(module_path, encoding: 'UTF-8')
override = YAML.load(text.lines.drop_while { |line| line.strip != '[YAML]' }.drop(1).join)
base = {
  'dns' => { 'fake-ip-range6' => 'fd00::/112', 'ipv6' => true },
  'proxy-groups' => [
    { 'name' => '🏠 自建节点自动选择', 'type' => 'url-test', 'use' => ['test'], 'filter' => '自建' },
    { 'name' => '⬇️ 下载自动选择', 'type' => 'url-test', 'use' => ['test'], 'filter' => '下载', 'tolerance' => 20 },
    { 'name' => '🇺🇸 美国节点', 'type' => 'url-test', 'use' => ['test'], 'filter' => '美国' },
    { 'name' => '🤖 AI服务', 'type' => 'select', 'proxies' => ['🏠 自建节点自动选择'] }
  ],
  'proxy-providers' => {
    'test' => {
      'type' => 'file', 'path' => './test.yaml',
      'override' => { 'udp' => true, 'skip-cert-verify' => true },
      'health-check' => { 'enable' => true, 'interval' => 300 }
    }
  },
  'rules' => ['MATCH,🤖 AI服务']
}
result = YAML.overwrite(Marshal.load(Marshal.dump(base)), override)
groups = result.fetch('proxy-groups').to_h { |group| [group.fetch('name'), group] }
raise 'duplicate group names' unless groups.size == result.fetch('proxy-groups').size
raise 'fake IPv6 survived' if result.fetch('dns').include?('fake-ip-range6')
%w[自建节点自动选择 下载自动选择].each do |suffix|
  group = groups.values.find { |item| item.fetch('name').end_with?(suffix) }
  raise 'fallback missing' unless group.fetch('type') == 'fallback'
  raise 'provider filter survived' if group.include?('use') || group.include?('filter') || group.include?('tolerance')
  raise 'unexpected fallback order' unless group.fetch('proxies') == ['🏠 自建节点池', '🇺🇸 美国备用池']
  raise 'lazy fallback' unless group.fetch('lazy') == false
end
raise 'self-hosted pool missing' unless groups.fetch('🏠 自建节点池').fetch('include-all-providers')
backup = groups.fetch('🇺🇸 美国备用池')
raise 'backup pool is not independent' unless backup.fetch('exclude-filter') == '自建'
raise 'backup pool lost its providers' unless backup.fetch('include-all-providers')
groups.values.select { |group| group.fetch('type') == 'url-test' }.each do |group|
  raise 'empty group can connect directly' unless group.fetch('empty-fallback') == 'REJECT'
end
provider = result.fetch('proxy-providers').fetch('test')
raise 'certificate verification disabled' unless provider.fetch('override').fetch('skip-cert-verify') == false
raise 'unrelated override lost' unless provider.fetch('override').fetch('udp')
raise 'provider interval changed' unless provider.fetch('health-check').fetch('interval') == 300
raise 'provider lazy checks' unless provider.fetch('health-check').fetch('lazy') == false
raise 'health check depends on DNS' unless provider.fetch('health-check').fetch('url') == 'https://1.1.1.1/cdn-cgi/trace'
raise 'unexpected health status' unless provider.fetch('health-check').fetch('expected-status') == 200
raise 'AI selection changed' unless groups.fetch('🤖 AI服务') == base.fetch('proxy-groups').last
raise 'rules changed' unless result.fetch('rules') == base.fetch('rules')
raise 'overwrite is not idempotent' unless YAML.overwrite(Marshal.load(Marshal.dump(result)), override) == result
puts 'PASS: native overwrite, failover order, empty-group guard, TLS, preserved settings, idempotence'
