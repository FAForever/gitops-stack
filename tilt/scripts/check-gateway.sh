#!/bin/bash
# Tilt checks the controller pod. Also exercise the Envoy Service it creates.
set -euo pipefail
kubectl -n kgateway rollout status deployment/faf-local --timeout=90s
kubectl -n kgateway port-forward service/faf-local 28080:80 28443:443 >/dev/null &
forward=$!
trap 'kill "$forward" 2>/dev/null || true' EXIT

host=hydra.faforever.localhost
for attempt in {1..30}; do
    kill -0 "$forward"
    if curl -fs --noproxy '*' --max-time 5 -H "Host: $host" \
        http://127.0.0.1:28080/.well-known/openid-configuration | grep -q '"issuer"'; then
        break
    fi
    if [ "$attempt" -eq 30 ]; then
        echo "Hydra discovery failed through the HTTP listener" >&2
        exit 1
    fi
    sleep 1
done
# Trust only the certificate generated for this local Gateway.
curl -fsS --noproxy '*' --max-time 10 --resolve "$host:28443:127.0.0.1" \
    --cacert <(kubectl -n kgateway get secret faf-local-tls -o jsonpath='{.data.tls\.crt}' | base64 -d) \
    "https://$host:28443/.well-known/openid-configuration" | grep -q '"issuer"'

# Both replay writers and live viewers use the URL returned by /replay/access.
replay_url=$(kubectl -n faf-apps get configmap faf-user-service -o jsonpath='{.data.REPLAY_URL}')
test "$replay_url" = "ws://replay-ws.faforever.localhost"
test "$(kubectl -n faf-apps get service faf-replay-server -o jsonpath='{.spec.ports[*].port}')" = "15001"

# A successful WebSocket stays open, so stop curl after reading the upgrade.
status=$(curl -s --noproxy '*' --http1.1 --max-time 2 -o /dev/null -w '%{http_code}' \
    -H "Host: ${replay_url#ws://}" -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
    -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
    http://127.0.0.1:28080/ || true)
if [ "$status" != 101 ]; then
    echo "Expected a replay WebSocket upgrade, got HTTP $status" >&2
    exit 1
fi
