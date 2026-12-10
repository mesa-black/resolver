# Unbound, the recursive resolver deployed by deploy/, and nothing else.
# The configuration is not here: it lives in a ConfigMap, so that it is read
# and changed in Git without rebuilding this image.
#
# Built by .github/workflows/image.yaml, pinned by digest in the
# Deployment. Installed at build time, never at run time. dnssec-root carries
# the root zone's trust anchor (the KSK), the one key every DNSSEC answer is
# checked against; Unbound keeps it current by itself (RFC 5011) from there.
FROM docker.io/library/alpine:3.22@sha256:5291449c3df73caf6ed85e649dec1b9e818b39a5d8c871e97afc13e9cd5e8fa8

#
# drill is a small dig (from ldns): the check pod (deploy/
# check.md) runs this same image, so that what tests the resolver is nothing
# pulled from elsewhere.
#
# wireguard-tools-wg is `wg` alone: the init container of the resolver's pod
# uses it to bring up the tunnel our own machines reach Unbound through
# (deploy/wg-up.sh). The tunnel itself is the kernel's.
#
# The base is pinned by digest, so that a build is reproducible; its own
# packages are then brought up to date, so that a fix published since that
# digest is in the image. Without this line, busybox, musl, OpenSSL and zlib
# stayed as the base shipped them, and the first scan found 21 known
# vulnerabilities, all fixed upstream. CI refuses an image with a HIGH or
# CRITICAL one that has a fix (.github/workflows/image.yaml).
RUN apk upgrade --no-cache \
 && apk add --no-cache unbound dnssec-root drill wireguard-tools-wg \
 && install -d -o unbound -g unbound -m 0750 /var/lib/unbound

# Alpine's unbound user. Unbound runs as it, with no capability: the pod lets
# it bind port 53 by lowering the privileged-port threshold for its own network
# namespace (net.ipv4.ip_unprivileged_port_start, in the Deployment).
USER 100:101

ENTRYPOINT ["/usr/sbin/unbound", "-d", "-p", "-c", "/etc/unbound/unbound.conf"]
