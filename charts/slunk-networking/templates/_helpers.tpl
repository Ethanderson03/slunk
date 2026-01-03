{{/*
Expand the name of the chart.
*/}}
{{- define "slunk-networking.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk-networking.fullname" -}}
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
{{- define "slunk-networking.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk-networking.labels" -}}
helm.sh/chart: {{ include "slunk-networking.chart" . }}
{{ include "slunk-networking.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk-networking.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk-networking.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: networking
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "slunk-networking.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "slunk-networking.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
