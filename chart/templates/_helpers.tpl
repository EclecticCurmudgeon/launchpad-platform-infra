{{/*
Reserved for shared template helpers as the chart grows. Nothing needs it yet
— component names + Release.Name are enough to keep resource names unique.
*/}}

{{/*
Health probes for a component (chart 0.4.0, Phase 8 item 8.9). Input:
dict "probes" (the component's probes: readiness / liveness / startup, each
{ path, port?, initialDelaySeconds?, periodSeconds?, timeoutSeconds?,
failureThreshold? } or { enabled: false }), "port" (the component's port),
"defaults" (.Values.probeDefaults). A kind is rendered only when present and
not disabled; missing timings come from the defaults.
*/}}
{{- define "launchpad.probes" -}}
{{- $port := .port -}}
{{- $defaults := .defaults -}}
{{- range $kind := list "readiness" "liveness" "startup" -}}
{{- $p := index ($.probes | default dict) $kind -}}
{{- if and $p (ne (toString (index $p "enabled")) "false") }}
{{ $kind }}Probe:
  httpGet:
    path: {{ $p.path | default "/healthz" }}
    port: {{ $p.port | default $port }}
  initialDelaySeconds: {{ $p.initialDelaySeconds | default (index $defaults $kind).initialDelaySeconds }}
  periodSeconds: {{ $p.periodSeconds | default (index $defaults $kind).periodSeconds }}
  timeoutSeconds: {{ $p.timeoutSeconds | default (index $defaults $kind).timeoutSeconds }}
  failureThreshold: {{ $p.failureThreshold | default (index $defaults $kind).failureThreshold }}
{{- end -}}
{{- end -}}
{{- end -}}
