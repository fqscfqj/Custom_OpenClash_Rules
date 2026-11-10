#!/bin/sh
set -eu

backup=${1:?Usage: rollback-openclash.sh /root/oc-backup-YYYYMMDD-HHMM}
backup=$(readlink -f "$backup")
case "$backup" in
    /root/oc-backup-*) ;;
    *) printf '%s\n' 'Refuse unexpected backup directory' >&2; exit 1 ;;
esac
[ -f "$backup/before.tgz" ] || exit 1

include=/etc/nftables.d/90-openclash-ipv6-dns.nft
disabled="$backup/ipv6-dns-disabled.nft"
if [ -e "$include" ]; then
    [ "$(readlink -f "$include")" = /etc/nftables.d/90-openclash-ipv6-dns.nft ] || exit 1
    [ "$(readlink -f "$disabled")" = "$backup/ipv6-dns-disabled.nft" ] || exit 1
    [ ! -e "$disabled" ] || exit 1
    sha256sum -c "$backup/ipv6-include.sha256" || exit 1
fi

/etc/init.d/openclash stop
if [ -e "$include" ]; then
    mv "$include" "$disabled"
fi
if nft list chain inet fw4 oc_ipv6_dns_redirect >/dev/null 2>&1; then
    nft delete chain inet fw4 oc_ipv6_dns_redirect
fi
tar -xzf "$backup/before.tgz" -C /
/etc/init.d/openclash start
printf '%s\n' 'Restored the point-in-time OpenClash backup; check DNS and service status.'
