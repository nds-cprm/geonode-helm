{{/*
Security helpers.
*/}}

{{/*
Is the chart rendered for OpenShift? global.compatibility.openshift.adaptSecurityContext:
force (always), disabled (never) or auto (when the security.openshift.io API is available).
*/}}
{{- define "geonode.isOpenShift" -}}
{{- $mode := dig "compatibility" "openshift" "adaptSecurityContext" "auto" (.Values.global | default dict) -}}
{{- if or (eq $mode "force") (and (eq $mode "auto") (.Capabilities.APIVersions.Has "security.openshift.io/v1")) -}}
true
{{- end -}}
{{- end }}

{{/*
Security context adapted to OpenShift: there the SCC assigns the UID, GID and fsGroup, so those fields are dropped.
Usage: include "geonode.securityContext" (dict "root" $ "context" .Values.utilityImage.securityContext)
*/}}
{{- define "geonode.securityContext" -}}
{{- $context := deepCopy (.context | default dict) -}}
{{- if include "geonode.isOpenShift" .root -}}
{{- $context = omit $context "runAsUser" "runAsGroup" "fsGroup" "fsGroupChangePolicy" "seLinuxOptions" -}}
{{- end -}}
{{- toYaml $context -}}
{{- end }}

{{/*
Image of the small utility containers (wait-for-* init containers and the helm test hook).
*/}}
{{- define "geonode.utilityImage" -}}
{{- printf "%s:%s" .Values.utilityImage.repository (toString .Values.utilityImage.tag) -}}
{{- end }}

{{/*
Utility init container fields: image, pull policy, security context and resources.
*/}}
{{- define "geonode.utilityContainer" -}}
image: {{ include "geonode.utilityImage" . }}
imagePullPolicy: {{ .Values.utilityImage.pullPolicy }}
securityContext:
  {{- include "geonode.securityContext" (dict "root" . "context" .Values.utilityImage.securityContext) | nindent 2 }}
{{- with .Values.utilityImage.resources }}
resources:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}
