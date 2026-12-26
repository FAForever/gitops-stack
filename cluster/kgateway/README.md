# FAF HTTPS traffic

Both paths use the same hostnames. The FAF proxy VM forwards TLS over the
private vSwitch to two separate kgateway Gateways on the dedicated server.

```text
Player → Cloudflare      → FAF proxy VM :443  → faf-cloudflare :8443
Player → Russian VM :443 → FAF proxy VM :9443 → faf-relay :19443
```

- **faf-cloudflare** requires TLS 1.3 from Cloudflare and takes the player IP
  from `CF-Connecting-IP`. Only this Gateway serves Argo CD, Grafana and Keel.
- **faf-relay** accepts TLS 1.2 and 1.3 from players. Both VMs pass TLS
  through and forward the player IP using PROXY v2. Envoy rebuilds the headers.

On test, Traefik still owns host port 8443. The Cloudflare Gateway stays
internal until cutover. The Russian VM currently sends only whoami directly to FAF.
