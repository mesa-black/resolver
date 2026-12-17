#!/bin/sh
# Adds the preshared key of one peer, by its tunnel address, to the Secret
# `wireguard`: add-preshared-key.sh 10.99.0.2
#
# The key is generated here and goes to two places only: the Secret, and this
# Mac's clipboard, to be pasted as `PresharedKey = …` under [Peer] in that
# peer's WireGuard configuration. It is printed nowhere. The pod reads it at
# its next start (kubectl -n resolver rollout restart deploy/unbound).
set -eu

address=${1:?usage: add-preshared-key.sh <peer address, e.g. 10.99.0.2>}
CTX=${CTX:-mesa-black}
# The resolver's own image, for `wg`. Same digest as in kustomization.yaml.
IMG=ghcr.io/mesa-black/resolver@sha256:dcba3466a9c2288c8cde4c0e20e3a72334d8f9fb136e5c3212fc90ca666818e0

psk=$(podman run --rm --entrypoint wg "$IMG" genpsk)
b64=$(printf '%s' "$psk" | base64)
kubectl --context "$CTX" -n resolver patch secret wireguard --type merge \
    -p "{\"data\":{\"psk.$address\":\"$b64\"}}" >/dev/null
printf '%s' "$psk" | pbcopy
echo "psk.$address stored in the Secret; the key is in the clipboard (PresharedKey = …)."
