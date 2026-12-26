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

Replay uploads and live viewing use `wss://replay-ws.faforever.xyz`.
The HTTPRoute forwards WebSocket traffic to `faf-replay-server:15001`.
