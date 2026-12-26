#!/bin/bash
set -eo pipefail
kubectl get httproutes.gateway.networking.k8s.io -A -o jsonpath='{.items[*].spec.hostnames[*]}' |
    tr ' ' '\n' | sort -u | awk 'NF { print "127.0.0.1", $0 }'
