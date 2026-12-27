# FAF HTTPS traffic

HAProxy on the FAF proxy VM passes TLS over the vSwitch to two kgateway
Gateways. Both serve the same player hostnames.

| Environment | Domain | HAProxy source | Gateway host |
| --- | --- | --- | --- |
| Test | `faforever.xyz` | `10.0.0.3/32` | `faftest2` at `10.0.1.2` |
| Production | `faforever.com` | `10.1.0.2/32` | `fafprod3` at `10.1.1.2` |

```text
Player → Cloudflare      → FAF proxy VM :443  → faf-cloudflare :18443
Player → Russian VM :443 → FAF proxy VM :9443 → faf-relay :19443
```

- **faf-cloudflare** requires TLS 1.3. Hetzner filters public TCP 443 to
  Cloudflare in production. Test also checks the source in HAProxy. Envoy
  reads the player IP from `CF-Connecting-IP`. Only this Gateway serves
  Argo CD, Grafana and Keel.
- **faf-relay** accepts TLS 1.2 and 1.3. Both VMs forward the player IP using
  PROXY v2. Envoy rebuilds the HTTP headers.

The main hostnames have no region label. Each entry in `regions` in
`config/test.yaml` or `config/prod.yaml` adds a regional apex, player hostnames and a DNS-01
wildcard. For example, `ru` adds `ru.faforever.xyz` and `api.ru.faforever.xyz`.
Point the regional apex and wildcard at the relay with DNS-only records.
Each region runs Hydra in `serve public` mode on port 4444 so login and
consent stay on the selected domain. Only the main Hydra serves the admin
API on 4445. They share PostgreSQL, secrets and the main issuer. Allow up
to 16 additional database connections per regional pod.

Replay uploads and live viewing share the `replay-ws` WebSocket route to
`faf-replay-server:15001` in every environment.

## Production cutover

1. Provide `CLOUDFLARE_API_TOKEN` for the `faforever.com` zone in Infisical
   under `prod` at `/cert-manager`. Check that the `cloudflare-dns` issuer
   and `kgateway/wildcard-faforever-com` certificate are Ready.
2. Verify private connectivity from the production proxy to both host ports.
   Check Hetzner's Cloudflare rules for public TCP 443 and restrict TCP 9443
   to the relay. HAProxy checks the relay peer before accepting its PROXY
   header and sends PROXY v2 to both Gateways.
3. Stage the new routes alongside the existing Traefik routes before
   switching HAProxy. The production ApplicationSet prunes removed app
   routes automatically. Coordinate Argo CD separately as its backend
   changes from HTTPS on 443 to HTTP on 80. Use `--grpc-web` for the CLI.
4. Check that both Gateways are Programmed and the HTTPRoute parents report
   Accepted and ResolvedRefs. Verify client IPs with whoami, sign-in, lobby
   and replay WebSockets. Check that admin hosts are unavailable on the relay.
5. Switch the Cloudflare backend from 8443 to 18443 and point DNS-only
   `ru.faforever.com` and `*.ru.faforever.com` at the production relay.
   Keep the old backend and routes available for rollback while sessions drain.

## HAProxy metrics

The monitoring chart scrapes each proxy every 30 seconds. Keep the native
Prometheus exporter on the private interface in both the gateway and
rollback configurations. Allow only the corresponding node to GET
`/metrics`. Keep `/stats` on loopback.

| Environment | Exporter | Allowed source |
| --- | --- | --- |
| Test | `10.0.0.3:8405` | `10.0.1.2/32` |
| Production | `10.1.0.2:8405` | `10.1.1.2/32` |

After switching, check `up{job="haproxy"}` in VictoriaMetrics and open
**08 · HAProxy** in the Grafana `faf-next` folder. A value of 1 confirms
the scrape. Check public traffic separately.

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
