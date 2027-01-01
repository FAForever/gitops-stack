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

Cert-manager uses `CLOUDFLARE_API_TOKEN` from the environment’s
`/cert-manager` folder in Infisical for DNS-01. Allow TCP 9443 from the
relay only. HAProxy checks the peer before accepting its PROXY header.

## Retiring the old ingress controller

The ApplicationSets preserve resources when a chart directory disappears.
Removing the Traefik chart left its Kubernetes objects behind. Merging this
change does not run the [one-time cleanup](../../scripts/retire-traefik.py).

Verify HAProxy uses ports 18443 and 19443, connections to 8443 have drained
and K3s still starts with `--disable traefik`. Run the server dry run with
`kubectl` pointed at the corresponding cluster.

```sh
python3 scripts/retire-traefik.py faftest2
python3 scripts/retire-traefik.py fafprod3
```

Review each plan before repeating the command with `--apply`, test first.
Deleting the old namespace also removes its disabled Deployment, ReplicaSets
and Cloudflare origin secret. The script leaves `kube-system/cloudflare-faf-com`
and the cert-manager wildcard in `kgateway` alone. It refuses to delete CRDs
with unexpected instances. After cleanup, check both listeners, sign-in,
lobby and replay WebSockets. The Argo CD CLI uses `--grpc-web`.

## HAProxy metrics

The monitoring chart scrapes each proxy every 30 seconds. Keep the native
Prometheus exporter on the private interface. Allow only the corresponding
node to GET `/metrics`. Keep `/stats` on loopback.

| Environment | Exporter | Allowed source |
| --- | --- | --- |
| Test | `10.0.0.3:8405` | `10.0.1.2/32` |
| Production | `10.1.0.2:8405` | `10.1.1.2/32` |

Check `up{job="haproxy"}` in VictoriaMetrics and open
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

## Regional browser login

The gateways overwrite `FAF-Region` with `global` or `ru`. With
`regionalLoginEnabled`, the website, voting and the FAF NodeBB plugin
use the configured regions and the request hostname to select a public
Hydra and an exact callback. The issuer and token endpoint stay on the
main domain. Website aliases each need their own callback to retain the
browser session.

Test on `faforever.xyz` first. Use images with regional login support,
including the user service that fills in `{{domain}}` in registration
mail. Publish the NodeBB plugin before restarting the forum. Check the
Hydra client initialization jobs have succeeded and the pods have
picked up their environment variables.

1. In a fresh browser session, sign in from `www.ru`, `clans.ru`,
   `voting.ru` and `forum.ru`. Verify Hydra, the user login page and
   the final callback stay regional. Reload to check the session.
2. Follow the activation email and the welcome email's Steam link.
   Check the Steam realm and return URL use the same regional host.
3. Repeat on the ordinary hosts. Check the voting client can request
   the `vote` scope without casting a vote.

To add a region, configure its gateway header, DNS and regional Hydra
along with the `regions` list. Keep the header value and DNS label equal.
