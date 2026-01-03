{{/*
Expand the name of the chart.
*/}}
{{- define "slunk.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk.fullname" -}}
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
{{- define "slunk.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk.labels" -}}
helm.sh/chart: {{ include "slunk.chart" . }}
{{ include "slunk.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Cluster name
*/}}
{{- define "slunk.clusterName" -}}
{{- .Values.global.clusterName | default "slunk" }}
{{- end }}

{{/*
Slurmctld service name
*/}}
{{- define "slunk.slurmctldService" -}}
{{- printf "%s-slurmctld" (include "slunk.fullname" .) }}
{{- end }}

{{/*
Slurmdbd service name
*/}}
{{- define "slunk.slurmdbdService" -}}
{{- printf "%s-slurmdbd" (include "slunk.fullname" .) }}
{{- end }}

{{/*
MariaDB service name
*/}}
{{- define "slunk.mariadbService" -}}
{{- printf "%s-mariadb" (include "slunk.fullname" .) }}
{{- end }}

{{/*
etcd service name
*/}}
{{- define "slunk.etcdService" -}}
{{- printf "%s-etcd" (include "slunk.fullname" .) }}
{{- end }}
