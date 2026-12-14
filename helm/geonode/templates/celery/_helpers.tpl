# Celery helpers
{{/*
Create a default fully qualified app name.
*/}}
{{- define "celery.fullname" -}}
{{- $name := ( include "geonode.fullname" . ) | trunc 57 | trimSuffix "-" -}}
{{- printf "%s-celery" $name }}
{{- end }}

{{/*
Celery Common labels
*/}}
{{- define "celery.labels" -}}
{{- include "celery.roleLabels" (dict "root" . "name" "celery" "component" "worker") }}
{{- end }}

{{/*
Celery Selector labels
*/}}
{{- define "celery.selectorLabels" -}}
{{- include "celery.roleSelectorLabels" (dict "root" . "name" "celery") }}
{{- end }}

{{/*
Labels of one Celery Deployment. "name" is the selector name: celery (worker, or the three roles in one pod),
celery-beat or celery-harvester. Changing the selector of an existing Deployment is refused by the API, so the
worker keeps "celery".
Usage: include "celery.roleLabels" (dict "root" $ "name" "celery-beat" "component" "scheduler")
*/}}
{{- define "celery.roleLabels" -}}
{{- $root := .root -}}
helm.sh/chart: {{ include "geonode.chart" $root }}
{{ include "celery.roleSelectorLabels" . }}
{{- if $root.Values.services.celery.image.tag }}
app.kubernetes.io/version: {{ $root.Values.services.celery.image.tag | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ $root.Release.Service }}
app.openshift.io/runtime: celery
app.kubernetes.io/component: {{ .component }}
app.kubernetes.io/part-of: geonode
{{- end }}

{{- define "celery.roleSelectorLabels" -}}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end }}

{{/*
Validation of the Celery roles. With services.celery.splitRoles.enabled off, one pod runs beat, worker and harvester
(celery-cmd of any image): a second pod means a second beat and duplicated periodic tasks.
*/}}
{{- define "celery.checkRoles" -}}
{{- $c := .Values.services.celery -}}
{{- if not (kindIs "map" $c.splitRoles) }}
{{- fail "services.celery.splitRoles is an object: use services.celery.splitRoles.enabled" }}
{{- end }}
{{- if not $c.splitRoles.enabled }}
{{- if or $c.autoscaling.enabled (gt (int $c.replicaCount) 1) }}
{{- fail "services.celery: more than one replica (replicaCount or autoscaling) needs services.celery.splitRoles.enabled: true. Without it each pod runs its own Celery Beat and the periodic tasks run once per pod" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
A Celery Deployment.
Usage: include "celery.deployment" (dict "root" $ "role" "worker" "name" "celery" "component" "worker"
  "fullname" "<name>" "replicas" 1 "strategy" (dict ...) "resources" (dict ...) "pingName" "worker@%h"
  "placement" <values with nodeSelector, tolerations and affinity>)
role: all, beat, worker or harvester (CELERY__ROLE of celery-cmd). pingName empty: no liveness probe (beat).
placement: nodeSelector, tolerations and affinity of this Deployment only (services.celery for the worker,
services.celery.splitRoles.<role> for beat and harvester); nothing is inherited.
*/}}
{{- define "celery.deployment" -}}
{{- $root := .root -}}
{{- $svc := $root.Values.services.celery -}}
{{- $geonodeBaseDir := include "geonode.appDir" $root -}}
{{- $sel := dict "root" $root "name" .name -}}
{{- $placement := .placement | default dict -}}
{{- $nodeSelector := $placement.nodeSelector -}}
{{- $tolerations := $placement.tolerations -}}
{{- $affinity := $placement.affinity -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .fullname }}
  labels:
    {{- include "celery.roleLabels" (dict "root" $root "name" .name "component" .component) | nindent 4 }}
spec:
  replicas: {{ .replicas }}
  selector:
    matchLabels:
      {{- include "celery.roleSelectorLabels" $sel | nindent 6 }}
  strategy:
    {{- toYaml .strategy | nindent 4 }}
  template:
    metadata:
      annotations:
        {{- include "geonode.podAnnotations" (dict "root" $root "component" "celery" "broker" true "files" (list "geonode-configmap.yaml" "secrets/main-secret.yaml" "secrets/database-secret.yaml" "secrets/mail-secret.yaml" "secrets/recaptcha-secret.yaml" "secrets/ldap-secret.yaml" "secrets/memcached-secret.yaml" "secrets/celery-secret.yaml" "django/django-settings-local-configmap.yaml")) | nindent 8 }}
      labels:
        org.{{ $root.Chart.Name }}/network: {{ $root.Release.Name }}-{{ $root.Release.Namespace }}
        {{- include "celery.roleSelectorLabels" $sel | nindent 8 }}
    spec:
      containers:
        - args:
            - celery-cmd
          command:
            - {{ printf "%s/entrypoint.sh" $geonodeBaseDir }}
          env:
            - name: IS_CELERY
              value: "true"
            {{- if ne .role "all" }}
            - name: CELERY__ROLE
              value: {{ .role | quote }}
            {{- end }}
            {{- if eq .role "beat" }}
            # No pidfile: /tmp may be a volume shared with other pods, whose PIDs mean nothing here
            - name: CELERY__BEAT_PIDFILE
              value: ""
            {{- end }}
            {{- include "geonode.celery.brokerEnv" $root | trim | nindent 12 }}
            {{- with $svc.extraEnv }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
          {{- with .pingName }}
          livenessProbe:
            exec:
              command:
                - sh
                - '-c'
                - celery inspect ping --destination {{ . | replace "%h" "$HOSTNAME" }}
            initialDelaySeconds: 30
            timeoutSeconds: 5
            periodSeconds: 30
            failureThreshold: 2
          {{- end }}
          envFrom:
            - configMapRef:
                name: {{ include "geonode.environment" $root }}
            - secretRef:
                name: {{ include "geonode.main-secret" $root }}
            - secretRef:
                name: {{ include "geonode.database-secret" $root }}
            {{- if $root.Values.configs.mail.enabled }}
            - secretRef:
                name: {{ include "geonode.mail-secret" $root }}
            {{- end }}
            {{- if $root.Values.configs.recaptcha.enabled }}
            - secretRef:
                name: {{ include "geonode.recaptcha-secret" $root }}
            {{- end }}
            {{- if $root.Values.configs.ldap.enabled }}
            - secretRef:
                name: {{ include "geonode.ldap-secret" $root }}
            {{- end }}
            {{- if or $root.Values.memcached.enabled ( not (empty $root.Values.configs.memcached.location) ) }}
            - secretRef:
                name: {{ include "geonode.memcached-secret" $root }}
            {{- end }}
          {{- with $svc.image }}
          image: {{ .repository }}:{{ .tag | default $root.Chart.AppVersion }}
          imagePullPolicy: {{ .pullPolicy }}
          {{- end }}
          name: {{ .fullname }}
          securityContext:
            {{- toYaml $svc.securityContext | nindent 12 }}
          resources:
            {{- toYaml .resources | nindent 12 }}
          {{- with $root.Values.volumes }}
          volumeMounts:
            - mountPath: {{ .statics.mountPath }}
              name: statics
            - mountPath: {{ .geoserverData.mountPath }}
              name: geoserver-data-dir
            - mountPath: {{ .data.mountPath }}
              name: data
            - mountPath: {{ .tmp.mountPath }}
              name: tmp
            - mountPath: {{ .backupRestore.mountPath }}
              name: backup-restore
            {{- end }}
            - mountPath: /var/lib/celery
              name: celery-state
            {{- if include "geonode.localSettings.enabled" $root }}
            {{- include "geonode.localSettings.volumeMount" $root | nindent 12 }}
            {{- end }}
      initContainers:
        - name: wait-for-django
          {{- include "geonode.utilityContainer" $root | nindent 10 }}
          command:
            - 'sh'
            - '-c'
            - >
              until wget -T 5 --spider {{ include "django.internalPath" $root }}
                do echo waiting for django...; sleep 2;
              done
      serviceAccountName: {{ include "geonode.serviceAccountName" $root }}
      securityContext:
        {{- toYaml $svc.podSecurityContext | nindent 8 }}
      {{- /* Only the split roles: the celery-cmd of the official image ignores SIGTERM (shell as PID 1) and every stop would wait the whole period */}}
      {{- if and $svc.splitRoles.enabled $svc.splitRoles.terminationGracePeriodSeconds }}
      terminationGracePeriodSeconds: {{ $svc.splitRoles.terminationGracePeriodSeconds }}
      {{- end }}
      restartPolicy: Always
      {{- with $nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- include "geonode.hostAliases" (dict "root" $root "component" "celery") | nindent 6 }}
      volumes:
        - name: statics
          persistentVolumeClaim:
            claimName: {{ include "geonode.statics-pvc" $root }}
        - name: geoserver-data-dir
          persistentVolumeClaim:
            claimName: {{ include "geonode.geoserver-data-pvc" $root }}
        - name: backup-restore
          persistentVolumeClaim:
            claimName: {{ include "geonode.backup-restore-pvc" $root }}
        - name: data
          persistentVolumeClaim:
            claimName: {{ include "geonode.data-pvc" $root }}
        - name: tmp
          persistentVolumeClaim:
            claimName: {{ include "geonode.tmp-pvc" $root }}
        # Worker statedb (configs.celery.stateDB): kept across container restarts, gone with the pod
        - name: celery-state
          emptyDir:
            sizeLimit: 64Mi
        {{- if include "geonode.localSettings.enabled" $root }}
        {{- include "geonode.localSettings.volume" $root | nindent 8 }}
        {{- end }}
{{- end }}

{{/*
HPA of a Celery Deployment.
Usage: include "celery.hpa" (dict "root" $ "fullname" "<name>" "labels" "<labels>" "service" <values> "valuesName" "celery")
*/}}
{{- define "celery.hpa" -}}
{{- with .service }}
{{- include "geonode.checkAutoscaling" (dict "name" $.valuesName "service" .) }}
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: {{ $.fullname }}
  labels:
    {{- $.labels | nindent 4 }}
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: {{ $.fullname }}
  minReplicas: {{ .autoscaling.minReplicas }}
  maxReplicas: {{ .autoscaling.maxReplicas }}
  metrics:
    {{- if .autoscaling.targetCPUUtilizationPercentage }}
    - type: Resource
      resource:
        name: cpu
        target:
          averageUtilization: {{ .autoscaling.targetCPUUtilizationPercentage }}
          type: Utilization
    {{- end }}
    {{- if .autoscaling.targetMemoryUtilizationPercentage }}
    - type: Resource
      resource:
        name: memory
        target:
          averageUtilization: {{ .autoscaling.targetMemoryUtilizationPercentage }}
          type: Utilization
    {{- end }}
{{- end }}
{{- end }}
