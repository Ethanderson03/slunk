{{/*
Expand the name of the chart.
*/}}
{{- define "slunk-compute.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk-compute.fullname" -}}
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
{{- define "slunk-compute.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk-compute.labels" -}}
helm.sh/chart: {{ include "slunk-compute.chart" . }}
{{ include "slunk-compute.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk-compute.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk-compute.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: compute
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "slunk-compute.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "slunk-compute.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Munge secret name
*/}}
{{- define "slunk-compute.mungeSecretName" -}}
{{- if .Values.auth.mungeSecret }}
{{- .Values.auth.mungeSecret }}
{{- else }}
{{- printf "%s-munge" (include "slunk-compute.fullname" .) }}
{{- end }}
{{- end }}

{{/*
slurmctld host
*/}}
{{- define "slunk-compute.slurmctldHost" -}}
{{- if .Values.cluster.slurmctldHost }}
{{- .Values.cluster.slurmctldHost }}
{{- else }}
{{- printf "%s-controller-slurmctld" .Release.Name }}
{{- end }}
{{- end }}
