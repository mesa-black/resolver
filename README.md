# resolver

BlackMesa's own DNS resolver: [Unbound](https://nlnetlabs.nl/projects/unbound/about/),
recursive and validating, on our server, reserved to our own machines.

This repository is what runs: Argo CD deploys `deploy/` as it is here, and the image is
built from `image/` by the workflow in `.github/workflows/`. Its history is the history of
the rules below.

## Why

On 24 November 2026 Quad9 stopped answering anyone in France rather than block names for a
broadcaster. Every large public resolver that still answers from France — Google,
Cloudflare, DNS4EU on all its tiers, its unfiltered one included — applies the French
court-ordered blocks. The post that tells how we found out:
[Un silence n'est pas une réponse](https://mesa.black/un-silence-n-est-pas-une-reponse/)
([English](https://mesa.black/en/silence-is-not-an-answer/),
[español](https://mesa.black/es/un-silencio-no-es-una-respuesta/)).

A resolver that answers what each domain's servers say, and nothing less, has to be one of
our own.

## The rules

Five, each written in [`deploy/unbound.conf`](deploy/unbound.conf), where the comments
say why, or in the network policies beside it.

1. **It blocks nothing.** No list, no filter, no zone of our own: it answers what the
   authoritative servers answer, from the root down. The only names it answers itself are
   Unbound's defaults for those the standards reserve (`localhost`, the reverse zones of
   private addresses, `.onion`, `.test`, `.invalid`; RFC 6761, RFC 6303).
2. **It checks DNSSEC.** Every signed answer is checked up to the root key; a bad signature
   is refused (SERVFAIL), with the reason in an extended DNS error (RFC 8914), and the good
   ones carry the `ad` flag.
3. **It keeps nothing.** No query log, no client address: a cache in memory, and on disk
   only the root trust anchor. Its log holds one line per start.
4. **It passes nothing of ours on.** No EDNS Client Subnet: the authoritative servers see
   the server's address, never a piece of a client's. QNAME minimisation (RFC 9156): each
   server is asked only the label it needs.
5. **It answers us alone.** Our machines reach it through a WireGuard tunnel whose peers
   are listed by public key ([`deploy/peers.conf`](deploy/peers.conf)); pods of our cluster
   through an internal Service, if they carry a label granted in Git. Nothing else on the
   internet can query it: a resolver open to all is an amplifier for attacks on third
   parties, and answering strangers is a responsibility we have not taken.

A change of rule is a commit here, reviewed and dated like any other.

## How it runs

One Kubernetes pod (k3s, single node, OVH, France), deployed by Argo CD from `deploy/`:

| Piece | What it does |
|---|---|
| `image/Dockerfile` | Alpine, `unbound`, `dnssec-root` (the root key), `drill` for the checks, `wg` for the tunnel; the base's packages brought up to date at each build. Built by CI, pinned by digest by hand: every lookup of ours goes through it |
| `.github/workflows/image.yaml`, `scan.yaml` | Trivy refuses an image with a known HIGH or CRITICAL vulnerability that has a fix, before it is pushed; the deployed digest is scanned again every Monday, and a failed run is the alert |
| Init container `wg-up` (`deploy/wg-up.sh`) | Root with one capability, `NET_ADMIN`, for a few lines: creates the WireGuard interface `wg0` in the pod's network namespace with `10.99.0.1`, loads the peers, exits. The interface is the kernel's and keeps working |
| Hardening in `unbound.conf` | Refuses a DNSSEC algorithm downgrade; never returns a private address for a public name (DNS rebinding: `10-0-0-1.nip.io` answers empty here); clears its caches past 10,000 unwanted replies (poisoning); empty answer to ANY; drops queries with implausible sizes |
| Container `unbound` | No root, no capability, read-only filesystem. Binds port 53 thanks to `net.ipv4.ip_unprivileged_port_start=53`, a sysctl that applies to the pod's own network namespace only |
| `hostPort` UDP 51820 | WireGuard on the server's address. WireGuard answers nothing to a packet not signed by a listed peer |
| `strategy: Recreate` | Two pods cannot hold the same host port: each change silences the resolver for a few seconds |
| Service `ClusterIP` | For the cluster's own pods, labelled `mesa.black/resolver-client=true`. No public address |
| NetworkPolicies | Default deny; in: the kubelet, WireGuard, labelled clients; out: port 53 of public addresses |
| Secret `wireguard` | The server's private key, created by `deploy/create-wireguard-secret.sh`, and one preshared key per peer, `psk.<its address>`, added by `deploy/add-preshared-key.sh`. Never in Git. Mounted with the script and the peers in one directory, `/etc/wireguard`: on the server, `wg` may read keys there and nowhere else (an AppArmor profile, by all evidence; a key under `/run/wireguard` stopped the resolver after a reboot on 2026-12-11) |
| Preshared keys | WireGuard's handshake rests on X25519, which a quantum computer would break: a tunnel recorded today could be read then. A preshared key mixes a symmetric secret into it that such a computer does not break. `wg-up.sh` refuses to start if a listed peer has none |

A client's side, for WireGuard (the tunnel carries the resolver's address and nothing
else; the client's other traffic never touches the server):

```ini
[Interface]
PrivateKey = <generated on the client: wg genkey>
Address = 10.99.0.2/32
DNS = 10.99.0.1

[Peer]
PublicKey = inbXlftb3l6i+R8A2a5H0ruNKfP4qdtFpdtxFTAtgX0=
Endpoint = 164.132.255.21:51820
PresharedKey = <this peer's preshared key, from add-preshared-key.sh>
AllowedIPs = 10.99.0.1/32
PersistentKeepalive = 25
```

Adding a machine: generate its key pair on it (`wg genkey | tee key | wg pubkey`), add a
`[Peer]` with its public key and the next address to `deploy/peers.conf`, run
`deploy/add-preshared-key.sh <address>` (the key lands in the Secret and in the clipboard,
printed nowhere), give the machine the configuration above with its own keys, commit.

## Checking it

[`deploy/check.md`](deploy/check.md) runs a throw-away pod that may talk to the resolver
and nothing else. Results on 2026-12-10, the same from the cluster and through the tunnel:

| Question | Answer |
|---|---|
| `mesa.black A` | NOERROR, `ad` |
| `dnssec-failed.org A` (signed wrong on purpose) | SERVFAIL |
| `nexistepas.mesa.black A` | NXDOMAIN, `ad` |
| `_443._tcp.www.huque.com TLSA` | NOERROR, `ad` |
| `o-o.myaddr.l.google.com TXT` | the server's address, no `edns0-client-subnet` |
| a pod without the client label | no answer (network policy) |
| `10-0-0-1.nip.io` (a public name for a private address) | NOERROR, empty: no rebinding |
| a WireGuard key not in `peers.conf` | no handshake |
| a listed key without the preshared key (local test) | no handshake |
| the server without a peer's preshared key (local test) | `wg-up` exits 1: the pod does not start |
| the image before the first upgrade, through the CI gate | refused (21 known vulnerabilities, 10 HIGH, all fixed upstream) |

## Signed, and dated

The rules are only worth something if anyone can check, later, what they said and when.

- [`sablier.json`](sablier.json) declares this repository to [Sablier](https://github.com/mesa-black/sablier):
  the five rules, the cryptography in play (WireGuard's X25519, ChaCha20-Poly1305, BLAKE2s and
  preshared keys; Unbound's DNSSEC checks) and how long each part must stay confidential. Its
  signature, [`sablier.json.sig`](sablier.json.sig), is by this repository's key (Ed25519 and
  ML-DSA-65); the public halves are in `sablier.json`.
- [`audit/`](audit/) holds the cryptographic inventory, signed with the same key, dated by three
  timestamp authorities in three jurisdictions (Certum, GlobalSign, DigiCert) and anchored in
  Bitcoin through OpenTimestamps: [PDF](audit/report.pdf) ([English](audit/en/report.pdf),
  [español](audit/es/report.pdf)). Sablier reads code; the cryptography here is the kernel's
  and Unbound's, so the inventory finds nothing to report in these files and says what it cannot
  see — the declaration is where that cryptography is written down.
- Each file that states a rule — `deploy/unbound.conf`, `deploy/networkpolicy.yaml`,
  `deploy/peers.conf`, `deploy/wg-up.sh` — has an OpenTimestamps proof beside it, `<file>.ots`:
  this exact content existed at that Bitcoin block. `make rules` anchors them again at each
  change of rule; `make anchor` completes the proofs a few hours later.

To check: `sablier verify audit/report.html.sig --declare=sablier.json`,
`sablier verify sablier.json.sig --declare=sablier.json`, and
`sablier anchor deploy/unbound.conf.ots` (or any OpenTimestamps client) for a rule.

## License

MIT, see [LICENSE](LICENSE). Unbound itself is BSD-licensed, by NLnet Labs.
