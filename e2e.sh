#!/bin/bash
set -u
ISO=$(ls out/*.iso | head -1); mkdir -p proof
cp /usr/share/OVMF/OVMF_VARS_4M.fd vars.fd; qemu-img create -q -f qcow2 disk.qcow2 60G
Q="qemu-system-x86_64 -accel kvm -cpu host -M q35 -m 6G -smp 4 -display none -vga std -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=vars.fd -drive if=virtio,file=disk.qcow2 -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22"
S="timeout 420 ssh -i id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=10 -o BatchMode=yes -p 2222 kairos@127.0.0.1"
# two private CAs, one server certificate from each
for n in one two; do N=${n^}
 openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=QA $N" -keyout ca-$n.key -out $n.pem 2>/dev/null
 openssl req -newkey rsa:2048 -nodes -subj "/CN=qa-$n.test" -keyout s-$n.key -out s-$n.csr 2>/dev/null
 openssl x509 -req -in s-$n.csr -CA $n.pem -CAkey ca-$n.key -CAcreateserial -days 20 -extfile <(echo "subjectAltName=DNS:qa-$n.test") -out s-$n.pem 2>/dev/null
done
openssl s_server -quiet -www -accept 9443 -cert s-one.pem -key s-one.key & 
openssl s_server -quiet -www -accept 9444 -cert s-two.pem -key s-two.key &
echo "== install $(date -u +%T)"
$Q -cdrom $ISO -boot d -serial file:proof/install-serial.log -qmp unix:qmp.sock,server,nowait & P=$!
for i in $(seq 180); do kill -0 $P 2>/dev/null || break; sleep 2; done
if kill -0 $P 2>/dev/null; then echo "install did not power off"; $S 'sudo journalctl -b --no-pager | tail -100'; kill $P; exit 1; fi
echo "== installed $(date -u +%T)"
$Q -serial file:proof/boot-serial.log & P=$!
up(){ for i in $(seq 120); do $S true 2>/dev/null && return 0; sleep 2; done; echo "no ssh"; tail -40 proof/boot-serial.log; return 1; }
settle(){ $S 'sudo timeout 60 systemctl is-system-running --wait' ; }
reboot_vm(){ local ob nb=; ob=$($S cat /proc/sys/kernel/random/boot_id); $S 'sudo systemctl reboot'; for i in $(seq 150); do sleep 2; nb=$($S cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$nb" ] && [ "$nb" != "$ob" ] && { settle; return 0; }; done; echo "REBOOT NOT CONFIRMED"; tail -40 proof/boot-serial.log; kill $P; exit 1; }
state(){ echo; echo "######## $1"; $S 'sudo sh -s' < state.sh; }
up || { kill $P; exit 1; }; settle
{
state "1 old release, before adding CAs"
echo "== operator adds CAs on the old release"
$S 'cat > /tmp/one.pem' < one.pem; $S 'cat > /tmp/two.pem' < two.pem
$S 'sudo sh -xc "cp /tmp/one.pem /usr/share/pki/trust/anchors/one.pem; echo OLD-COPY > /usr/share/pki/trust/anchors/clash.pem; mkdir -p /usr/local/.state/usr-share-pki-trust.bind/anchors /etc/pki/trust/anchors; cp /tmp/two.pem /usr/local/.state/usr-share-pki-trust.bind/anchors/two.pem; echo KEEP-ME > /etc/pki/trust/anchors/clash.pem; update-ca-certificates; sync"'
reboot_vm; state "2 old release, CAs added, rebooted"
echo "== upgrade $(date -u +%T)"
$S 'sudo kairos-agent upgrade --source oci:10.0.2.2:5000/qa:new 2>&1; echo "upgrade rc=$?"' > proof/upgrade.log; tail -4 proof/upgrade.log
reboot_vm; state "3 first boot after upgrade"
reboot_vm; state "4 second boot after upgrade"
echo "== operator removes CA one from /etc/pki/trust/anchors and refreshes the store"
$S 'sudo sh -xc "rm -f /etc/pki/trust/anchors/one.pem; update-ca-certificates; ls /etc/pki/trust/anchors; sync"'
$S 'sudo sh -s' < state.sh | grep -E 'QA One|QA one'
reboot_vm; state "5 boot after the operator removed CA one"
} 2>&1 | tee proof/states.txt
$S 'sudo journalctl -b --no-pager' > proof/journal-final.txt
kill $P; pkill openssl; exit 0
