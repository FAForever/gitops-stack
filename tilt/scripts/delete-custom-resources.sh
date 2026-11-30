#!/bin/bash

# Deletes all objects of the given resource types (e.g. alloy.collectors.grafana.com) before tilt down.
# The objects are deleted while their operators are still running so the operators can process their finalizers.
# Any objects still stuck after the timeout (e.g. the operator is not running) have their finalizers removed.

timeout="${DELETE_TIMEOUT:-30s}"

for resource in "$@"; do
  if ! kubectl get "$resource" --all-namespaces --ignore-not-found -o name >/dev/null 2>&1; then
    continue
  fi

  echo "Deleting all $resource"
  if kubectl delete "$resource" --all --all-namespaces --ignore-not-found --wait=true --timeout="$timeout"; then
    continue
  fi

  for object in $(kubectl get "$resource" --all-namespaces --ignore-not-found -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\n"}{end}' 2>/dev/null); do
    namespace="${object%%/*}"
    name="${object#*/}"
    echo "Removing finalizers from stuck $resource $object"
    kubectl patch "$resource" "$name" ${namespace:+--namespace "$namespace"} --type=merge -p '{"metadata":{"finalizers":null}}'
  done
done
