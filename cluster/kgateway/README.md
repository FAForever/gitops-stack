# FAF test gateway

This pilot runs alongside Traefik on faftest2. Its only route is
`whoami.faforever.xyz`. The existing Cloudflare route stays in place.

## Deployment

Argo CD discovers the charts on `develop` through [app-set-test.yaml](../../app-set-test.yaml).
The test overrides opt in to the pilot. With production or local values the
two new charts render nothing and whoami keeps its existing resources.

| ApplicationSet | Chart | Owns |
| --- | --- | --- |
| `cluster` | [cert-manager](../cert-manager) | cert-manager, its CRDs, the InfisicalSecret and the Cloudflare DNS-01 ClusterIssuer |
| `cluster` | [kgateway](.) | kgateway, its extension CRDs, the private Gateway, policies and wildcard Certificate |
| `faf-k8s` | [whoami](../../ops/whoami) | The HTTPRoute alongside the service it targets in `faf-ops` |

Traefik owns the shared Gateway API v1.4 CRDs. Keep them installed when
upgrading controllers or retiring Traefik. kgateway 2.4.9 works with this bundle.

In Infisical Cloud US, use project `k3s-cluster-zj-th`, environment `test`,
folder `/cert-manager`, key `CLOUDFLARE_API_TOKEN`. Scope the Cloudflare
token to `faforever.xyz` with Zone Read and DNS Edit. The existing operator
uses the machine identity in `faf-ops` and creates the Secret in
`cert-manager`. Keep that folder dedicated to this credential.

On a fresh cluster, check that the controllers and issuer are ready before
troubleshooting the Certificate or route. Retry a failed sync if a dependency
was still installing.

```sh
kubectl --context faf-test -n argocd get applications cert-manager kgateway whoami
kubectl --context faf-test get clusterissuer cloudflare-dns
kubectl --context faf-test -n kgateway get certificate,gateway
kubectl --context faf-test -n faf-ops get httproute faf-relay-whoami
```

## Verify the private path

The Gateway listens on the node's private address using hostPort. Reserve
`10.0.1.2:19443` for one implementation only. The NetworkPolicy admits traffic
from `10.0.0.3/32`, the FAF test proxy. Envoy expects a PROXY header before TLS.
The certificate uses Let's Encrypt DNS-01 and stays in the kgateway namespace.

From the FAF test proxy, check the route without changing DNS or exposing a
new public listener. curl sends PROXY v1. The HAProxy relay path uses v2.

```sh
curl --haproxy-protocol --noproxy '*' \
  --connect-to whoami.faforever.xyz:443:10.0.1.2:19443 \
  https://whoami.faforever.xyz/
```

Expect a valid certificate and the proxy's private IP in CF-Connecting-IP,
X-Real-IP and X-Forwarded-For. A connection without PROXY must fail.

## FAF proxy VM

The NixOS test VM defines both TCP paths in `/etc/nixos/main.nix`.

| Port | Incoming traffic | Private destination |
| --- | --- | --- |
| 443 | Cloudflare, ordinary TLS | Traefik on `10.0.1.2:8443` |
| 9443 | Russian relay, PROXY followed by TLS | kgateway on `10.0.1.2:19443` |

Both backends send PROXY v2. Keep the port 9443 source restriction in both
Hetzner and HAProxy. HAProxy must check the connection source **before**
`expect-proxy layer4` replaces it with the player address. The relay can
assert any address, so trusting it for whoami is a separate decision from
trusting it for login or moderation.

The relay sends only `whoami.faforever.xyz` down the private path.
Check it end to end from a client without changing DNS. The three address
headers should match the client's public IPv4 address.

```sh
curl -4 --noproxy '*' --resolve whoami.faforever.xyz:443:91.142.74.228 \
  https://whoami.faforever.xyz/
```

Other names still go through Cloudflare, which sees the relay as the visitor.
Do not send PROXY to the regular Cloudflare endpoint.

## Rollback

Return whoami to the relay's Cloudflare backend and close the test proxy's
9443 firewall rule. Set `relayEnabled: false` in `ops/whoami/values-test.yaml`
to remove the HTTPRoute. To retire the private listener, remove the Gateway
and its policies from the chart after checking for other consumers. Verify
the host port closes. Keep the shared CRDs and any controllers, certificates
or issuers used by other workloads.
