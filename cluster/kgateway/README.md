# FAF HTTPS traffic

Both paths use the same hostnames and reach the same services. The FAF proxy
VM forwards TLS over the private vSwitch to the dedicated Kubernetes server.

```text
Player → Cloudflare      → FAF proxy VM :443  → Dedicated server :8443
Player → Russian VM :443 → FAF proxy VM :9443 → Dedicated server :19443
```

- **Cloudflare** terminates the player's TLS connection, sets
  `CF-Connecting-IP` and opens a new TLS connection to FAF.
- **Russian relay** passes TLS through both VMs. Each HAProxy forwards the
  player's IP using PROXY v2. Only the Russian VM can connect to port 9443.
  Envoy terminates TLS on the server and rebuilds the IP headers.

On test, Traefik still handles Cloudflare. Its replacement listener is internal
to kgateway. Both listeners serve the player routes. Argo CD, Grafana and Keel
attach only to the Cloudflare listener. The Russian VM currently forwards only
`whoami.faforever.xyz` directly to FAF.
