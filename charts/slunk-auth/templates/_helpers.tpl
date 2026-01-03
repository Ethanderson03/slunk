{{/*
Expand the name of the chart.
*/}}
{{- define "slunk-auth.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk-auth.fullname" -}}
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
{{- define "slunk-auth.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk-auth.labels" -}}
helm.sh/chart: {{ include "slunk-auth.chart" . }}
{{ include "slunk-auth.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk-auth.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk-auth.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: auth
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "slunk-auth.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "slunk-auth.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Munge secret name
*/}}
{{- define "slunk-auth.mungeSecretName" -}}
{{- if .Values.munge.key.existingSecret }}
{{- .Values.munge.key.existingSecret }}
{{- else }}
{{- printf "%s-munge" (include "slunk-auth.fullname" .) }}
{{- end }}
{{- end }}

{{/*
JWT secret name
*/}}
{{- define "slunk-auth.jwtSecretName" -}}
{{- if .Values.jwt.key.existingSecret }}
{{- .Values.jwt.key.existingSecret }}
{{- else }}
{{- printf "%s-jwt" (include "slunk-auth.fullname" .) }}
{{- end }}
{{- end }}
