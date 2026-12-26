# FAF test gateway

This pilot runs alongside Traefik on faftest2. Its only route is
`whoami.faforever.xyz`. The current Cloudflare path stays in place. No production
ApplicationSet watches this directory.

## Bootstrap

Use the FAF test Kubernetes context. The existing Traefik application owns
the standard Gateway API v1.4 CRDs. kgateway 2.4.9 supports this bundle and
installs its own extension CRDs. Plan a separate Gateway API ownership
migration before removing Traefik or upgrading to kgateway 2.5.

1. In Infisical Cloud US, use project `k3s-cluster-zj-th`, environment `test`,
   folder `/cert-manager`, key `CLOUDFLARE_API_TOKEN`. Scope the Cloudflare
   token to `faforever.xyz` with Zone Read and DNS Edit. The existing operator
   uses the machine identity in `faf-ops` and creates the Secret in
   `cert-manager`. Keep that folder dedicated to this credential.
2. Apply the two controller Applications, then wait for both to be Synced
   and Healthy. The standalone cert-manager chart owns its CRDs.
3. Apply the relay Application after the charts are on `develop`. During a
   branch preview, set the Git targetRevision in both kgateway.yaml and
   relay.yaml to the preview ref. Reapply these files after merge to track
   develop. The cert-manager chart version stays pinned.

```sh
kubectl --context faf-test apply -f testing/gateway/cert-manager.yaml -f testing/gateway/kgateway.yaml
kubectl --context faf-test -n argocd get applications cert-manager kgateway
kubectl --context faf-test apply -f testing/gateway/relay.yaml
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

The normal Cloudflare path sees the relay as the visitor. Before routing
players to the new listener, verify the IP headers from two networks.
Do not send PROXY to the regular Cloudflare endpoint.

## Rollback

Keep the existing Traefik and Cloudflare path. To stop the pilot, close the
9443 rule and remove the relay frontend and backend on the test VM. Disable the
relay Application's automatic sync, remove the HTTPRoute and Gateway, and
verify the host port closes. Keep the shared Gateway API CRDs, the existing
Traefik application, and any issuers or controllers used by other workloads.
