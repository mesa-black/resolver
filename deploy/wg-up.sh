#!/bin/sh
# Brings up wg0, the tunnel our own machines reach the resolver through, in the
# pod's network namespace, then exits. The interface is the kernel's: it keeps
# working with no process behind it, and Unbound, which runs without any
# privilege, answers on it. This init container is the only one allowed to
# configure the network (NET_ADMIN), and only for these few lines.
#
# The tunnel leads to 10.99.0.1, Unbound, and nowhere else: nothing routes or
# translates addresses from wg0 to the cluster or the internet.
set -eu

# A restarted pod keeps its network namespace: start from nothing.
ip link del wg0 2>/dev/null || true

ip link add wg0 type wireguard
# The private key comes from the Secret `wireguard` (create-wireguard-secret.sh),
# read from a file and never passed on a command line.
wg set wg0 listen-port 51820 private-key /run/wireguard/private.key
wg addconf wg0 /etc/wireguard/peers.conf

# Each peer's preshared key, from the same Secret (psk.<its address>). The
# handshake rests on X25519, which a quantum computer would break: a tunnel
# recorded today could be read then. A preshared key mixes a symmetric secret
# into it, which that computer does not break (WireGuard's own answer, in its
# paper). No peer without one: a missing key stops the pod here.
awk '/^PublicKey/ {k=$3} /^AllowedIPs/ {split($3, a, "/"); print k, a[1]}' /etc/wireguard/peers.conf |
while read -r key address; do
    psk=/run/wireguard/psk.$address
    if [ ! -s "$psk" ]; then
        echo "no preshared key for $address ($psk): run add-preshared-key.sh $address" >&2
        exit 1
    fi
    wg set wg0 peer "$key" preshared-key "$psk"
done
ip address add 10.99.0.1/24 dev wg0
ip link set wg0 up

# The public half and the peers, for the pod's log: nothing secret.
wg show wg0 | grep -v -e 'private key' -e 'preshared key'
