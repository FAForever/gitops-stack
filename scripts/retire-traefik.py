#!/usr/bin/env python3
"""One-time cleanup for the two FAF clusters that used to run Traefik."""

import argparse
import json
import subprocess
import sys


def kubectl(*args):
    return subprocess.check_output(["kubectl", "--request-timeout=30s", *args], text=True).strip()


def get(*args):
    return json.loads(kubectl("get", *args, "-o", "json"))


def require(ok, message):
    if not ok:
        sys.exit(message)


def ready(obj, status, *required):
    generation = obj["metadata"]["generation"]
    current = {
        c["type"]
        for c in status.get("conditions", [])
        if c["status"] == "True" and c.get("observedGeneration") == generation
    }
    missing = set(required) - current
    require(not missing, f"{obj['metadata']['name']} missing current conditions {missing}")


def check_gateway(zone):
    secret = "wildcard-faforever-" + zone
    cert = get("certificate.cert-manager.io", secret, "-n", "kgateway")
    ready(cert, cert["status"], "Ready")
    for name in ("faf-cloudflare", "faf-relay"):
        gw = get("gateway.gateway.networking.k8s.io", name, "-n", "kgateway")
        ready(gw, gw["status"], "Programmed")
        https = next(s for s in gw["spec"]["listeners"] if s["name"] == "https")
        require(https["tls"]["certificateRefs"][0]["name"] == secret, f"Unexpected TLS secret on {name}")
        listener = next(s for s in gw["status"]["listeners"] if s["name"] == "https")
        ready(gw, listener, "Accepted", "ResolvedRefs", "Programmed")
        require(listener["attachedRoutes"] > 0, f"No routes on {name}")

    # Check the replacements for the three surviving IngressRoutes.
    for ns, name in (
        ("argocd", "argocd-server"),
        ("faf-apps", "faf-relay-faf-telemetry-server"),
        ("faf-ops", "faf-relay-whoami"),
    ):
        route = get("httproute.gateway.networking.k8s.io", name, "-n", ns)
        parents = {
            p["parentRef"]["name"]: p
            for p in route["status"]["parents"]
            if p["controllerName"] == "kgateway.dev/kgateway"
            and p["parentRef"].get("namespace") == "kgateway"
        }
        ready(route, parents["faf-cloudflare"], "Accepted", "ResolvedRefs")
        if ns != "argocd":
            ready(route, parents["faf-relay"], "Accepted", "ResolvedRefs")


def check_namespace(zone):
    # Deleting a namespace cascades to every namespaced API, including custom ones.
    types = kubectl("api-resources", "--namespaced", "--verbs=list", "-o", "name").split()
    resources = ",".join(t for t in types if t not in ("events", "events.events.k8s.io"))
    objects = kubectl("get", resources, "-n", "traefik", "-o", "name").split()
    allowed = {
        "configmap/kube-root-ca.crt",
        "serviceaccount/default",
        "serviceaccount/traefik",
        "deployment.apps/traefik",
        "secret/cloudflare-faf-" + zone,
        "tlsoption.traefik.io/default",
        "tlsstore.traefik.io/default",
    }
    extra = [o for o in objects if o not in allowed and not o.startswith("replicaset.apps/traefik-")]
    require(not extra, f"Unexpected resources in traefik namespace: {extra}")
    for obj in objects:
        if obj.startswith(("deployment.apps/", "replicaset.apps/")):
            workload = get(obj, "-n", "traefik")
            require(workload["spec"]["replicas"] == 0, f"{obj} is still enabled")
            if obj.startswith("replicaset.apps/"):
                owners = workload["metadata"].get("ownerReferences", [])
                require(
                    any(o["kind"] == "Deployment" and o["name"] == "traefik" for o in owners),
                    f"Unexpected owner for {obj}",
                )
    return objects


# Resources outside the old namespace, including the earlier bundled K3s install.
cleanup = {
    "argocd": [
        "ingressroutes.traefik.io/argocd-server",
        "serverstransports.traefik.io/argocd-server-transport",
    ],
    "faf-apps": ["ingressroutes.traefik.io/faf-telemetry-server"],
    "faf-ops": ["ingressroutes.traefik.io/whoami"],
    "traefik": ["tlsoptions.traefik.io/default", "tlsstores.traefik.io/default"],
    "default": ["secret/traefik-secret-user"],
    "kube-system": [
        "configmap/chart-content-traefik",
        "secret/chart-values-traefik",
        "secret/traefik-secret-user",
        "serviceaccount/helm-traefik",
        "serviceaccount/kube-system-traefik",
    ],
    "": [
        "clusterrolebinding/helm-kube-system-traefik",
        "clusterrolebinding/kube-system-traefik-kube-system",
        "clusterrolebinding/traefik-traefik",
        "clusterrole/kube-system-traefik-kube-system",
        "clusterrole/traefik-traefik",
        "ingressclass/kube-system-traefik",
        "ingressclass/traefik",
    ],
}


def check_crds(crds, allowed):
    for crd in crds:
        for obj in get(crd, "-A")["items"]:
            meta = obj["metadata"]
            key = (meta.get("namespace", ""), crd + "/" + meta["name"])
            require(key in allowed, f"Unexpected object under Traefik CRD: {key}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("node", choices=["faftest2", "fafprod3"])
    parser.add_argument("--apply", action="store_true", help="Delete resources instead of a server dry run")
    args = parser.parse_args()
    zone = "com" if args.node == "fafprod3" else "xyz"
    require(kubectl("get", "nodes", "-o", "name") == "node/" + args.node, "Wrong Kubernetes cluster")
    require(
        not kubectl(
            "get", "applications.argoproj.io", "traefik", "-n", "argocd", "--ignore-not-found", "-o", "name"
        ),
        "Argo CD still manages Traefik",
    )
    require(not kubectl("get", "ingress", "-A", "-o", "name"), "Review remaining Ingress resources")
    require(
        not kubectl(
            "get",
            "helmcharts.helm.cattle.io",
            "traefik",
            "traefik-crd",
            "-n",
            "kube-system",
            "--ignore-not-found",
            "-o",
            "name",
        ),
        "K3s still manages Traefik",
    )
    check_gateway(zone)
    contents = check_namespace(zone)
    if contents:
        print("Namespace traefik contains", *contents, sep="\n  ", flush=True)
    crds = sorted(
        o["metadata"]["name"]
        for o in get("crd")["items"]
        if o["spec"]["group"] in ("traefik.io", "hub.traefik.io")
    )
    check_crds(crds, {(ns, obj) for ns, objects in cleanup.items() for obj in objects})

    def remove(ns, objects):
        if not objects:
            return
        scope = ["-n", ns] if ns else []
        mode = ["--wait=true", "--timeout=90s"] if args.apply else ["--dry-run=server", "--wait=false"]
        result = kubectl("delete", *mode, "--ignore-not-found", *scope, *objects)
        if result:
            print(ns or "cluster", result, sep="\n", flush=True)

    for ns, objects in cleanup.items():
        # A previous cleanup may already have removed the custom API.
        remove(ns, [o for o in objects if ".traefik.io/" not in o or o.split("/")[0] in crds])
    if args.apply:
        check_namespace(zone)
    remove("", ["namespace/traefik"])
    # Do a final check after namespace termination as CRD deletion cascades cluster-wide.
    if args.apply:
        check_crds(crds, set())
    remove("", ["crd/" + crd for crd in crds])


if __name__ == "__main__":
    main()
