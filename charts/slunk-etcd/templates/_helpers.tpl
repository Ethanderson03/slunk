{{/*
Expand the name of the chart.
*/}}
{{- define "slunk-etcd.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "slunk-etcd.fullname" -}}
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
{{- define "slunk-etcd.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "slunk-etcd.labels" -}}
helm.sh/chart: {{ include "slunk-etcd.chart" . }}
{{ include "slunk-etcd.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: slunk
{{- end }}

{{/*
Selector labels
*/}}
{{- define "slunk-etcd.selectorLabels" -}}
app.kubernetes.io/name: {{ include "slunk-etcd.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: etcd
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "slunk-etcd.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "slunk-etcd.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Generate initial cluster configuration
*/}}
{{- define "slunk-etcd.initialCluster" -}}
{{- $fullname := include "slunk-etcd.fullname" . -}}
{{- $replicas := int .Values.etcd.replicas -}}
{{- $peerPort := int .Values.service.peerPort -}}
{{- range $i := until $replicas -}}
{{- if gt $i 0 }},{{ end -}}
{{ $fullname }}-{{ $i }}=http://{{ $fullname }}-{{ $i }}.{{ $fullname }}-headless:{{ $peerPort }}
{{- end -}}
{{- end }}

{{/*
Generate endpoints
*/}}
{{- define "slunk-etcd.endpoints" -}}
{{- $fullname := include "slunk-etcd.fullname" . -}}
{{- $replicas := int .Values.etcd.replicas -}}
{{- $clientPort := int .Values.service.clientPort -}}
{{- range $i := until $replicas -}}
{{- if gt $i 0 }},{{ end -}}
http://{{ $fullname }}-{{ $i }}.{{ $fullname }}-headless:{{ $clientPort }}
{{- end -}}
{{- end }}
