#!/bin/sh
# Creates the Secret `wireguard` in the namespace resolver: the private key of
# the resolver's end of the tunnel. Run once, from a Mac with podman and the
# kubectl pointed at the cluster (context in CTX, default mesa-black).
#
# The key is generated here, goes straight into the Secret, and is printed
# nowhere. What is printed is its public half, which goes into each client's
# configuration. To change the key: delete the Secret, run this again, update
# the clients.
set -eu

CTX=${CTX:-mesa-black}
# The resolver's own image, for `wg`. Same digest as in kustomization.yaml.
IMG=ghcr.io/mesa-black/resolver@sha256:dcba3466a9c2288c8cde4c0e20e3a72334d8f9fb136e5c3212fc90ca666818e0

if kubectl --context "$CTX" -n resolver get secret wireguard >/dev/null 2>&1; then
    echo "The Secret wireguard already exists; delete it first to change the key." >&2
    exit 1
fi

key=$(podman run --rm --entrypoint wg "$IMG" genkey)
printf '%s' "$key" | kubectl --context "$CTX" -n resolver create secret generic wireguard \
    --from-file=private.key=/dev/stdin
printf 'public key of the resolver: '
printf '%s' "$key" | podman run --rm -i --entrypoint wg "$IMG" pubkey
