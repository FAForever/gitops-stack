# FAF test traffic

HAProxy on the FAF proxy VM passes TLS over the vSwitch to two kgateway
Gateways on faftest2. Both serve the same player hostnames.

```text
Player → Cloudflare      → FAF proxy VM :443  → faf-cloudflare :18443
Player → Russian VM :443 → FAF proxy VM :9443 → faf-relay :19443
```

- **faf-cloudflare** requires TLS 1.3. HAProxy accepts Cloudflare source
  ranges and Envoy reads the player IP from `CF-Connecting-IP`. Only this
  Gateway serves Argo CD, Grafana and Keel.
- **faf-relay** accepts TLS 1.2 and 1.3. Both VMs forward the player IP using
  PROXY v2. Envoy rebuilds the HTTP headers. The Russian VM currently sends
  only whoami directly to FAF.

Raw replay TCP goes straight to the node on port 15000. A separate Service
exposes only that port on `faf-cloudflare`, where the `replay` listener
forwards it to `faf-replay-server` through a TCPRoute.
