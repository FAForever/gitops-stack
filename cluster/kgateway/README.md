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
  whoami and the Russian test names directly to FAF.

The main hostnames have no region label. Each entry in `regions` in
`config/test.yaml` adds a regional apex, player hostnames and a DNS-01
wildcard. For example, `ru` adds `ru.faforever.xyz` and `api.ru.faforever.xyz`.
Point the regional apex and wildcard at the relay with DNS-only records.
Each region runs Hydra in `serve public` mode on port 4444 so login and
consent stay on the selected domain. Only the main Hydra serves the admin
API on 4445. They share PostgreSQL, secrets and the main issuer. Allow up
to 16 additional database connections per regional pod.

Replay uploads and live viewing use `wss://replay-ws.faforever.xyz`.
The HTTPRoute forwards WebSocket traffic to `faf-replay-server:15001`.

## Follow-up for local development

Developers run browser clients on arbitrary `localhost` or `127.0.0.1` ports
against FAF test. The custom Hydra and user service HTTPRoutes handle CORS
because kgateway's CORS policy cannot match those origins by regex.

Move preflight handling and CORS response headers into each service, then
switch both to the shared HTTPRoute chart. Keep the loopback allowlist
test-only and allow credentials only on the user service.

## Gateway API upgrades

Argo CD and Tilt load the same upstream [standard bundle](https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.1/standard-install.yaml)
from `crds/gateway-api.yaml`. The `kgateway-crds` dependency supplies kgateway's own APIs.
When upgrading, replace the bundle in place and verify its release checksum.
Deleting a CRD would also delete its Gateways or routes.

Gateway API v1.7.1 SHA-256 is `cf9ea2a1d53aec68bacc6cc47985cdd8143b6fb217ef6e6944693555acb67f54`.
