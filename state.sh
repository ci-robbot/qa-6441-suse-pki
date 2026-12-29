A=/etc/pki/trust/anchors
. /etc/os-release; echo "$PRETTY_NAME | $(grep -E '^KAIROS_VERSION=' /etc/kairos-release) | $(grep -E '^KAIROS_INIT_VERSION=' /etc/kairos-release) | boot_state=$(kairos-agent state get boot 2>/dev/null)"
echo "-- pki mounts"; findmnt -rno TARGET,SOURCE | grep pki || echo none
echo "-- $A"; ls -la $A
echo "-- old sources"; ls -la /usr/local/.state/usr-share-pki-trust-anchors.bind /usr/local/.state/usr-share-pki-trust.bind /usr/local/.state/usr-share-pki-trust.bind/anchors 2>&1
echo "-- clash.pem: $(cat $A/clash.pem 2>&1 | head -1)"
echo "-- trust list"; for n in "QA One" "QA Two"; do printf '%s: ' "$n"; trust list | grep -c "label: $n"; done
for p in 9443:one 9444:two; do curl -s -o /dev/null --max-time 10 --resolve qa-${p#*:}.test:${p%:*}:10.0.2.2 https://qa-${p#*:}.test:${p%:*}/; echo "https to server signed by QA ${p#*:}: curl rc=$?"; done
echo "-- stage"; ls -la /system/oem/01_pki_trust_migrate.yaml 2>&1
journalctl -b --no-pager -o short-monotonic | grep -iE 'pki trust|migrate certs|update-ca-cert' | tail -12
echo "-- failed units"; systemctl --failed --no-legend --no-pager
