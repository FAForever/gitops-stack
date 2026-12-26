{{/* Callers supply the host labels and own their rules in the service chart.
     An empty label explicitly includes the zone apex. */}}
{{- define "faf.httpRoute" -}}
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: faf-relay-{{ .root.Chart.Name }}
  namespace: {{ .root.Release.Namespace }}
spec:
  parentRefs:
    {{- if not .cloudflareOnly }}
    - name: faf-relay
      namespace: kgateway
      sectionName: https
    {{- end }}
    - name: faf-cloudflare
      namespace: kgateway
      sectionName: https
  hostnames:
    {{- range .hosts }}
    - {{ if . }}{{ . }}.{{ end }}{{ $.root.Values.baseDomain }}
    {{- end }}
{{- end }}
