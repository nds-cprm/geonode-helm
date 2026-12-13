{{/*
Expand the name of the chart.
*/}}
{{- define "geonode.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "geonode.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "geonode.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "geonode.labels" -}}
helm.sh/chart: {{ include "geonode.chart" . }}
{{ include "geonode.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "geonode.selectorLabels" -}}
app.kubernetes.io/name: {{ include "geonode.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "geonode.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "geonode.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Define app dir
*/}}
{{- define "geonode.appDir" -}}
{{- printf "/usr/src/%s" (ternary "project" "geonode" .Values.configs.geonodeProject.isGeoNodeProject) -}}
{{- end }}

{{/*
Django settings package: the project name (geonode-project) or "geonode" (official image)
*/}}
{{- define "geonode.appPackage" -}}
{{- ternary .Values.configs.geonodeProject.name "geonode" .Values.configs.geonodeProject.isGeoNodeProject -}}
{{- end }}

{{/*
Path where the local_settings.py complement is mounted, next to the package's settings.py
*/}}
{{- define "geonode.localSettingsPath" -}}
{{- printf "%s/%s/local_settings.py" (include "geonode.appDir" .) (include "geonode.appPackage" .) -}}
{{- end }}

{{/*
"true" when there is a local_settings.py complement (configs.django.settings): inline content, an existing
ConfigMap or an existing Secret. Also validates the settings block.
*/}}
{{- define "geonode.localSettings.enabled" -}}
{{- $s := .Values.configs.django.settings | default dict -}}
{{- if $s.override -}}
{{- fail "configs.django.settings.override was removed: the local_settings.py is now a complement that imports the package settings (geonode.settings, or <project>.settings in geonode-project mode). Set configs.django.settings.content (or existingConfigMap/existingSecret) and remove override" -}}
{{- end -}}
{{- $sources := 0 -}}
{{- range (list $s.content $s.existingConfigMap $s.existingSecret) }}{{ if . }}{{ $sources = add1 $sources }}{{ end }}{{ end -}}
{{- if gt $sources 1 -}}
{{- fail "configs.django.settings: use only one of content, existingConfigMap and existingSecret" -}}
{{- end -}}
{{- if and $s.useSecret (not $s.content) -}}
{{- fail "configs.django.settings.useSecret applies only to content (an existing object is used as it is)" -}}
{{- end -}}
{{- if gt $sources 0 }}true{{ end -}}
{{- end }}

{{/*
Name of the ConfigMap or Secret made by the chart from configs.django.settings.content
*/}}
{{- define "geonode.settings-local" -}}
{{- printf "%s-local-settings" (include "geonode.fullname" .) }}
{{- end }}

{{/*
Volume with the local_settings.py complement (use only when geonode.localSettings.enabled)
*/}}
{{- define "geonode.localSettings.volume" -}}
{{- $s := .Values.configs.django.settings -}}
- name: local-settings
{{- if $s.existingSecret }}
  secret:
    secretName: {{ $s.existingSecret }}
{{- else if $s.existingConfigMap }}
  configMap:
    name: {{ $s.existingConfigMap }}
{{- else if $s.useSecret }}
  secret:
    secretName: {{ include "geonode.settings-local" . }}
{{- else }}
  configMap:
    name: {{ include "geonode.settings-local" . }}
{{- end }}
{{- end }}

{{/*
Mount of the local_settings.py complement, next to the package's settings.py
*/}}
{{- define "geonode.localSettings.volumeMount" -}}
{{- $s := .Values.configs.django.settings -}}
- name: local-settings
  mountPath: {{ include "geonode.localSettingsPath" . }}
  subPath: {{ ternary ($s.existingKey | default "local_settings.py") "local_settings.py" (or (not (empty $s.existingConfigMap)) (not (empty $s.existingSecret))) }}
  readOnly: true
{{- end }}

{{/*
Define configmaps
*/}}
{{- define "geonode.environment" -}}
{{- printf "%s-envs" (include "geonode.fullname" .) }}
{{- end }}

{{- define "geonode.uwsgi-override" -}}
{{- printf "%s-uwsgi-conf" (include "geonode.fullname" .) }}
{{- end }}

{{- define "geonode.backup-restore-settings" -}}
{{- printf "%s-backup-settings" (include "geonode.fullname" .) }}
{{- end }}

{{/*
Backup CronJob name. CronJob names are limited to 52 characters
(the controller appends an 11-character suffix to the Job names).
*/}}
{{- define "geonode.backup-cronjob" -}}
{{- printf "%s-backup" (include "geonode.fullname" . | trunc 45 | trimSuffix "-") }}
{{- end }}


{{/*
Default host
*/}}
{{/*
Public URL scheme: externalProxy.proto when TLS ends outside the chart, https with ingress.tlsSecretName, else http
*/}}
{{- define "geonode.publicScheme" -}}
{{- if .Values.configs.externalProxy.enabled -}}
{{- .Values.configs.externalProxy.proto -}}
{{- else -}}
{{- ternary "http" "https" (empty .Values.ingress.tlsSecretName) -}}
{{- end -}}
{{- end }}

{{- define "geonode.hostname" -}}
{{- default (printf "%s.%s.%s" .Release.Name .Release.Namespace .Values.configs.domain) .Values.ingress.hostname }}
{{- end }}

{{/*
Define PVC names
*/}}
{{- define "geonode.backup-restore-pvc" -}}
{{- default (printf "%s-backup" (include "geonode.fullname" .)) .Values.volumes.backupRestore.volumeName -}}
{{- end }}

{{- define "geonode.data-pvc" -}}
{{- default (printf "%s-data" (include "geonode.fullname" .)) .Values.volumes.data.volumeName -}}
{{- end }}

{{- define "geonode.geoserver-data-pvc" -}}
{{- default (printf "%s-geoserver" (include "geonode.fullname" .)) .Values.volumes.geoserverData.volumeName -}}
{{- end }}

{{- define "geonode.statics-pvc" -}}
{{- default (printf "%s-static" (include "geonode.fullname" .)) .Values.volumes.statics.volumeName -}}
{{- end }}

{{- define "geonode.tmp-pvc" -}}
{{- default (printf "%s-tmp" (include "geonode.fullname" .)) .Values.volumes.tmp.volumeName -}}
{{- end }}

{{/*
Define Secret names
*/}}
{{- define "geonode.main-secret" -}}
{{- default (printf "%s-main" (include "geonode.fullname" .)) .Values.configs.existingSecret -}}
{{- end }}

{{- define "geonode.database-secret" -}}
{{- default (printf "%s-database" (include "geonode.fullname" .)) .Values.configs.postgres.existingSecret -}}
{{- end }}

{{/*
Percent-encodes a value for the user or password part of a URL (RFC 3986): urlquery turns a space into "+",
which URL decoders keep as "+", so it becomes %20 (a literal "+" is already %2B).
*/}}
{{- define "geonode.urlEncode" -}}
{{- urlquery (toString .) | replace "+" "%20" -}}
{{- end }}

{{- /*
Fails when a password has characters that the GeoNode images cannot carry. The django
entrypoint (invoke update, in the core and in geonode-project) writes
GEONODE_DATABASE_PASSWORD, GEONODE_GEODATABASE_PASSWORD and GEOSERVER_ADMIN_PASSWORD into
$HOME/.override_env with an unquoted `echo export X=value` and sources that file; the
GeoServer images source it too and put the admin password into an XML body unescaped.
Usage: include "geonode.imageSafePassword" (dict "value" $password "field" "configs.x.password")
*/ -}}
{{- define "geonode.imageSafePassword" -}}
{{- if not (regexMatch "^[A-Za-z0-9@%+,./:=_-]+$" (toString .value)) }}
{{- fail (printf "%s may only use letters, digits and @ %% + , . / : = _ - : the GeoNode and GeoServer entrypoints pass it through the shell (and an XML body) unquoted, so spaces, quotes, $, &, ;, #, <, > and similar characters crash the pods at boot" .field) }}
{{- end }}
{{- end }}

{{- define "geonode.mail-secret" -}}
{{- printf "%s-mail" (include "geonode.fullname" .) }}
{{- end }}

{{- define "geonode.recaptcha-secret" -}}
{{- printf "%s-recaptcha" (include "geonode.fullname" .) }}
{{- end }}

{{- define "geonode.memcached-secret" -}}
{{- printf "%s-memcached" (include "geonode.fullname" .) }}
{{- end }}

{{- define "geonode.celery-secret" -}}
{{- default (printf "%s-celery" (include "geonode.fullname" .)) .Values.configs.celery.existingSecret -}}
{{- end }}

{{/*
Celery broker and result backend URLs, as container env entries.
Credentials never go to the ConfigMap:
- bundled Redis: the password comes from the Redis subchart Secret (also with auth.existingSecret)
  and is expanded into the URLs by Kubernetes ($(REDIS_PASSWORD));
- external broker: the URLs come from a Secret (configs.celery.existingSecret or one made by the chart).
*/}}
{{- define "geonode.celery.brokerEnv" -}}
{{- if .Values.redis.enabled -}}
{{- $redisHost := printf "%s-master" (include "common.names.fullname" .Subcharts.redis) -}}
{{- $redisPort := .Values.redis.master.service.ports.redis | default 6379 | int -}}
{{- $credentials := "" -}}
{{- if .Values.redis.auth.enabled -}}
{{- $credentials = ":$(REDIS_PASSWORD)@" -}}
{{- if not .Values.redis.auth.existingSecret }}
{{- $password := required "redis.auth.password is required (or redis.auth.existingSecret): the Redis port is reachable from the whole cluster" .Values.redis.auth.password | toString }}
{{- if eq $password "123456" }}
{{- fail "redis.auth.password is the old public default of this chart: set a strong password" }}
{{- end }}
{{- if regexMatch "[@:/?#%\\[\\] ]" $password }}
{{- fail "redis.auth.password must not contain URL special characters (@ : / ? # % [ ] or space): it is used inside the Celery broker URL" }}
{{- end }}
{{- end }}
- name: REDIS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "redis.secretName" .Subcharts.redis }}
      key: {{ include "redis.secretPasswordKey" .Subcharts.redis }}
{{ end -}}
- name: BROKER_URL
  value: {{ printf "redis://%s%s:%d/0" $credentials $redisHost $redisPort | quote }}
- name: CELERY_RESULT_BACKEND
  value: {{ printf "redis://%s%s:%d/1" $credentials $redisHost $redisPort | quote }}
{{- else -}}
- name: BROKER_URL
  valueFrom:
    secretKeyRef:
      name: {{ include "geonode.celery-secret" . }}
      key: BROKER_URL
- name: CELERY_RESULT_BACKEND
  valueFrom:
    secretKeyRef:
      name: {{ include "geonode.celery-secret" . }}
      key: CELERY_RESULT_BACKEND
{{- end -}}
{{- end }}

{{/*
Pod annotations: user podAnnotations plus a checksum of every ConfigMap/Secret the component consumes,
so that "helm upgrade" restarts the pods only when their configuration changes (deterministic, GitOps-friendly).
Usage: include "geonode.podAnnotations" (dict "root" $ "component" "django" "files" (list "geonode-configmap.yaml" ...) "broker" true)
The Redis Secret comes from the subchart (or auth.existingSecret), so the Redis auth values are hashed instead;
rotating a password kept in an existingSecret needs "kubectl rollout restart".
*/}}
{{- define "geonode.podAnnotations" -}}
{{- $root := .root -}}
{{- $config := "" -}}
{{- range .files -}}
{{- $config = print $config (include (print $root.Template.BasePath "/" .) $root) -}}
{{- end -}}
{{- if and .broker $root.Values.redis.enabled -}}
{{- $config = print $config (toJson $root.Values.redis.auth) -}}
{{- end -}}
checksum/config: {{ sha256sum $config }}
{{- with (index $root.Values.services .component).podAnnotations }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
hostAliases for django and celery: services.<component>.extraHosts plus, with services.nginx.bootHostAlias,
"geonode" and "nginx" pointing to 127.0.0.1. "invoke update" resolves one of these names (geonode up to 5.1,
nginx from 5.2) in a loop and never uses the result; without the alias each pod waits up to ~28 s when no Service
has that name.
Usage: include "geonode.hostAliases" (dict "root" $ "component" "django")
*/}}
{{- define "geonode.hostAliases" -}}
{{- $hosts := (index .root.Values.services .component).extraHosts | default list -}}
{{- if .root.Values.services.nginx.bootHostAlias -}}
{{- $hosts = append $hosts (dict "ip" "127.0.0.1" "hostnames" (list "geonode" "nginx")) -}}
{{- end -}}
{{- with $hosts }}
hostAliases:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{- define "geonode.ldap-secret" -}}
{{- printf "%s-ldap" (include "geonode.fullname" .) }}
{{- end }}

{{/*
DB Service - hostname
*/}}
{{- define "geonode.db.hostname" -}}
{{- if not .Values.postgresql.enabled }}
{{- $dbHost := .Values.configs.postgres.host -}}
{{- if not $dbHost }}
{{- fail "If 'postgresql.enabled' is False, you must set a valid PostgreSQL credentials on 'configs.postgres'" -}}
{{- end }} 
{{- $dbHost }}
{{- else -}}
{{- printf "%s-postgresql.%s.svc.cluster.local" .Release.Name .Release.Namespace -}}
{{- end }}
{{- end }}

{{/*
Memcached service - hostname
*/}}
{{- define "geonode.memcached.hostname" -}}
{{- if not .Values.memcached.enabled }}
{{- .Values.configs.memcached.location -}}
{{- else -}}
{{ $memcachedPort := ( default 11211 $.Values.memcached.service.ports.memcached ) | toString }}
{{- printf "%s-memcached.%s.svc.cluster.local:%s" .Release.Name .Release.Namespace $memcachedPort -}}
{{- end }}
{{- end }}

{{/*
configs.languages as the Python literal read by the settings (ast.literal_eval): a tuple of (code, name)
pairs, with a trailing comma so that one language is still a tuple. Quotes and backslashes are escaped.
*/}}
{{- define "geonode.pyLanguages" -}}
{{- $items := list -}}
{{- range . -}}
{{- $code := include "geonode.pyString" (required "configs.languages: every entry needs a code" .code) -}}
{{- $name := include "geonode.pyString" (required "configs.languages: every entry needs a name" .name) -}}
{{- $items = append $items (printf "(%s, %s)" $code $name) -}}
{{- end -}}
{{- printf "%s," (join ", " $items) -}}
{{- end }}

{{- define "geonode.pyString" -}}
{{- printf "'%s'" (toString . | replace "\\" "\\\\" | replace "'" "\\'") -}}
{{- end }}

{{/*
Official GeoNode with the MapStore client: geonode/settings.py keeps only the MapStore languages
(de-de, en-us, es-es, fr-fr, it-it) that contain one of the configs.languages codes as a substring
(all five when configs.languages is empty), and Django refuses a LANGUAGE_CODE outside them
(translation.E004, the django pod does not start). Fails at render time with the same rule:
LANGUAGE_CODE, or its part before a hyphen, must be one of the kept codes, or a kept code must start
with that part and a hyphen. Skipped for geonode-project images and with a local_settings.py complement
(configs.django.settings), which may redefine LANGUAGES.
*/}}
{{- define "geonode.checkLanguages" -}}
{{- $c := .Values.configs -}}
{{- if and (not $c.geonodeProject.isGeoNodeProject) (eq ($c.gisClient.layerPreviewLibrary | default "mapstore") "mapstore") (not (include "geonode.localSettings.enabled" .)) -}}
{{- $mapstore := list "de-de" "en-us" "es-es" "fr-fr" "it-it" -}}
{{- $kept := list -}}
{{- range $ms := $mapstore -}}
{{- if not $c.languages -}}
{{- $kept = append $kept $ms -}}
{{- else -}}
{{- range $c.languages -}}
{{- if and (contains (toString .code) $ms) (not (has $ms $kept)) -}}
{{- $kept = append $kept $ms -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $code := lower (toString $c.languageCode) -}}
{{- $parts := splitList "-" $code -}}
{{- $candidates := list -}}
{{- range $i, $_ := $parts -}}
{{- $candidates = append $candidates (join "-" (slice $parts 0 (add1 $i))) -}}
{{- end -}}
{{- $ok := false -}}
{{- range $candidates -}}
{{- if has . $kept -}}{{- $ok = true -}}{{- end -}}
{{- end -}}
{{- range $kept -}}
{{- if hasPrefix (printf "%s-" (first $parts)) . -}}{{- $ok = true -}}{{- end -}}
{{- end -}}
{{- if not $ok -}}
{{- fail (printf "configs.languageCode %q is not available in the official GeoNode with the MapStore client: geonode/settings.py keeps only de-de, en-us, es-es, fr-fr and it-it, and with these configs.languages only [%s] remain, so Django refuses it (translation.E004). Use one of them (e.g. en or en-us), a geonode-project image (configs.geonodeProject.isGeoNodeProject) or a local_settings.py complement (configs.django.settings.content) to redefine LANGUAGES" (toString $c.languageCode) (join ", " $kept)) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Fails the render when the HPA of a component uses a metric whose resource has no requests (or limits, copied to
requests by Kubernetes): the HPA cannot compute the utilization and never scales.
Usage: include "geonode.checkAutoscaling" (dict "name" "django" "service" .Values.services.django)
*/}}
{{- define "geonode.checkAutoscaling" -}}
{{- $s := .service -}}
{{- $res := $s.resources | default dict -}}
{{- $req := $res.requests | default dict -}}
{{- $lim := $res.limits | default dict -}}
{{- range $metric, $key := dict "cpu" "targetCPUUtilizationPercentage" "memory" "targetMemoryUtilizationPercentage" }}
{{- if and (index $s.autoscaling $key) (not (or (index $req $metric) (index $lim $metric))) }}
{{- fail (printf "services.%s.autoscaling.%s is set but services.%s.resources has no requests.%s (or limits.%s): the HPA cannot compute the utilization. Set the resources or unset the target" $.name $key $.name $metric $metric) -}}
{{- end }}
{{- end }}
{{- end }}
