{{/*
Expand the name of the chart.
*/}}
{{- define "slunk-controller.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk-controller.fullname" -}}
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
{{- define "slunk-controller.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk-controller.labels" -}}
helm.sh/chart: {{ include "slunk-controller.chart" . }}
{{ include "slunk-controller.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk-controller.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk-controller.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
slurmctld selector labels
*/}}
{{- define "slunk-controller.slurmctld.selectorLabels" -}}
{{ include "slunk-controller.selectorLabels" . }}
app.kubernetes.io/component: slurmctld
{{- end }}

{{/*
slurmdbd selector labels
*/}}
{{- define "slunk-controller.slurmdbd.selectorLabels" -}}
{{ include "slunk-controller.selectorLabels" . }}
app.kubernetes.io/component: slurmdbd
{{- end }}

{{/*
slurmrestd selector labels
*/}}
{{- define "slunk-controller.slurmrestd.selectorLabels" -}}
{{ include "slunk-controller.selectorLabels" . }}
app.kubernetes.io/component: slurmrestd
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "slunk-controller.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "slunk-controller.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
slurmctld hostname
*/}}
{{- define "slunk-controller.slurmctldHost" -}}
{{ include "slunk-controller.fullname" . }}-slurmctld-0.{{ include "slunk-controller.fullname" . }}-slurmctld-headless
{{- end }}

{{/*
slurmdbd hostname
*/}}
{{- define "slunk-controller.slurmdbdHost" -}}
{{ include "slunk-controller.fullname" . }}-slurmdbd
{{- end }}

{{/*
Munge secret name
*/}}
{{- define "slunk-controller.mungeSecretName" -}}
{{- if .Values.auth.mungeSecret }}
{{- .Values.auth.mungeSecret }}
{{- else }}
{{- printf "%s-munge" (include "slunk-controller.fullname" .) }}
{{- end }}
{{- end }}

{{/*
JWT secret name
*/}}
{{- define "slunk-controller.jwtSecretName" -}}
{{- if .Values.auth.jwtSecret }}
{{- .Values.auth.jwtSecret }}
{{- else }}
{{- printf "%s-jwt" (include "slunk-controller.fullname" .) }}
{{- end }}
{{- end }}

{{/*
Database secret name
*/}}
{{- define "slunk-controller.dbSecretName" -}}
{{- if .Values.slurmdbd.database.existingSecret }}
{{- .Values.slurmdbd.database.existingSecret }}
{{- else }}
{{- printf "%s-db" (include "slunk-controller.fullname" .) }}
{{- end }}
{{- end }}
