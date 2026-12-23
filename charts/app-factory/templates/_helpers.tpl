{{- define "app-factory.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "app-factory.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := include "app-factory.name" . }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "app-factory.componentName" -}}
{{- printf "%s-%s" (include "app-factory.fullname" .root) .component | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "app-factory.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | quote }}
app.kubernetes.io/name: {{ include "app-factory.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: app-factory
{{- end }}

{{- define "app-factory.selectorLabels" -}}
app.kubernetes.io/name: {{ include "app-factory.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "app-factory.componentLabels" -}}
{{ include "app-factory.labels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "app-factory.componentSelectorLabels" -}}
{{ include "app-factory.selectorLabels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "app-factory.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "app-factory.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- required "serviceAccount.name is required when serviceAccount.create=false" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "app-factory.image" -}}
{{- $repository := required (printf "%s image repository is required" .component) .image.repository -}}
{{- $digest := required (printf "%s image digest must pin an immutable sha256 digest" .component) .image.digest -}}
{{- if not (regexMatch "^sha256:[a-f0-9]{64}$" $digest) -}}
{{- fail (printf "%s image digest must match sha256:<64 lowercase hex characters>" .component) -}}
{{- end -}}
{{- printf "%s@%s" $repository $digest -}}
{{- end }}

{{- define "app-factory.imagePullSecrets" -}}
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
{{ toYaml . }}
{{- end }}
{{- end }}
