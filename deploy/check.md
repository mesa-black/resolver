# Checking the resolver

A pod that may ask Unbound and nothing else (see `check-to-unbound` in
networkpolicy.yaml), running the resolver's own image for `drill`. It needs
both labels: the first gives it its egress, the second (the client label) is
what Unbound's own ingress rule accepts. Without the second, every query ends
in a network error, which is the policy working: try it once. It is not
part of the deployment: started by hand, deleted by hand.

```sh
IMG=$(kubectl -n resolver get deploy unbound -o jsonpath='{.spec.template.spec.containers[0].image}')
IP=$(kubectl -n resolver get svc unbound -o jsonpath='{.spec.clusterIP}')

kubectl -n resolver run resolver-check --image="$IMG" --restart=Never \
  --labels=app.kubernetes.io/name=resolver-check,mesa.black/resolver-client=true \
  --overrides='{"spec":{"automountServiceAccountToken":false,"securityContext":{"runAsNonRoot":true,"runAsUser":100,"runAsGroup":101,"seccompProfile":{"type":"RuntimeDefault"}}}}' \
  --command -- sleep 600
kubectl -n resolver wait --for=condition=Ready pod/resolver-check

ask() { kubectl -n resolver exec resolver-check -- drill -D "$@" @"$IP" | grep -E 'rcode|flags|edns0'; }
ask mesa.black A
ask dnssec-failed.org A
ask nexistepas.mesa.black A
ask _443._tcp.www.huque.com TLSA
kubectl -n resolver exec resolver-check -- drill TXT o-o.myaddr.l.google.com @"$IP" | grep -A3 'ANSWER SECTION'

kubectl -n resolver delete pod resolver-check
```

What to expect:

- `mesa.black A`: `rcode: NOERROR`, flags with `ad`: validated.
- `dnssec-failed.org A`: `rcode: SERVFAIL`: badly signed on purpose, refused.
- `nexistepas.mesa.black A`: `rcode: NXDOMAIN`, with `ad`: proven not to exist.
- the TLSA record: `NOERROR` with `ad`: what DANE needs.
- what Google sees: the server's own address (164.132.255.21) and no
  `edns0-client-subnet` line: no piece of a client's address leaves.
