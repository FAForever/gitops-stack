#!/bin/bash
set -eu

# kgateway ships its own CRDs separately from the standard Gateway API.
version=v1.4.0
sha=6a4029e661446d64add866a00ecdc40c14219b68777ab614c5cdaac0adb481f1
file=.helm-cache/gateway-api.yaml
mkdir -p .helm-cache
if ! echo "$sha  $file" | sha256sum -c --status 2>/dev/null; then
    curl -fsSL --retry 3 "https://github.com/kubernetes-sigs/gateway-api/releases/download/$version/standard-install.yaml" -o "$file.tmp"
    echo "$sha  $file.tmp" | sha256sum -c --status
    mv "$file.tmp" "$file"
fi
