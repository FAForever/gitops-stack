{{/* The test clients run on arbitrary localhost ports. Gateway API's CORS
     origin list cannot express that, so only echo an Origin that matches
     the same anchored regexes as Traefik. Only the user service allows cookies. */}}
{{- define "faf.loginRules" -}}
{{- $cors := .root.Values.cors }}
{{- if $cors.enabled }}
apiVersion: gateway.kgateway.dev/v1alpha1
kind: DirectResponse
metadata:
  name: {{ .root.Chart.Name }}-preflight
  namespace: {{ .root.Release.Namespace }}
spec:
  status: 204
---
{{- end }}
{{ include "faf.httpRoute" . }}
  rules:
    {{- if $cors.enabled }}
    {{- range $preflight := list true false }}
    - matches:
        - headers:
            - name: Origin
              type: RegularExpression
              value: {{ join "|" $cors.allowOriginListRegex | quote }}
          {{- if $preflight }}
          method: OPTIONS
          {{- end }}
      filters:
        - type: ResponseHeaderModifier
          responseHeaderModifier:
            add:
              - name: Vary
                value: Origin
            set:
              - name: Access-Control-Allow-Origin
                value: "%REQ(ORIGIN)%"
              {{- if $.credentials }}
              - name: Access-Control-Allow-Credentials
                value: "true"
              {{- end }}
              {{- if $preflight }}
              - name: Access-Control-Allow-Methods
                value: "GET, POST, OPTIONS"
              - name: Access-Control-Allow-Headers
                value: "Content-Type, Authorization, X-HMAC"
              - name: Access-Control-Max-Age
                value: "600"
              {{- end }}
      {{- if $preflight }}
        - type: ExtensionRef
          extensionRef:
            group: gateway.kgateway.dev
            kind: DirectResponse
            name: {{ $.root.Chart.Name }}-preflight
      {{- else }}
      backendRefs:
        - name: {{ $.root.Chart.Name }}
          port: {{ $.port }}
      {{- end }}
    {{- end }}
    {{- end }}
    - backendRefs:
        - name: {{ .root.Chart.Name }}
          port: {{ .port }}
{{- end }}
