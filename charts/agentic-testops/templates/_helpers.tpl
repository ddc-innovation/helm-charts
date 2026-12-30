{{- define "agentic-testops.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "agentic-testops.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := include "agentic-testops.name" . }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "agentic-testops.componentName" -}}
{{- printf "%s-%s" (include "agentic-testops.fullname" .root) .component | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "agentic-testops.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | quote }}
app.kubernetes.io/name: {{ include "agentic-testops.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: agentic-testops
{{- end }}

{{- define "agentic-testops.selectorLabels" -}}
app.kubernetes.io/name: {{ include "agentic-testops.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "agentic-testops.componentLabels" -}}
{{ include "agentic-testops.labels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "agentic-testops.componentSelectorLabels" -}}
{{ include "agentic-testops.selectorLabels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "agentic-testops.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "agentic-testops.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- required "serviceAccount.name is required when serviceAccount.create=false" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "agentic-testops.image" -}}
{{- $repository := required (printf "%s image repository is required" .component) .image.repository -}}
{{- $digest := required (printf "%s image digest must pin an immutable sha256 digest" .component) .image.digest -}}
{{- if not (regexMatch "^sha256:[a-f0-9]{64}$" $digest) -}}
{{- fail (printf "%s image digest must match sha256:<64 lowercase hex characters>" .component) -}}
{{- end -}}
{{- $tag := default "" .image.tag -}}
{{- if $tag -}}
{{- if not (regexMatch "^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$" $tag) -}}
{{- fail (printf "%s image tag is invalid" .component) -}}
{{- end -}}
{{- printf "%s:%s@%s" $repository $tag $digest -}}
{{- else -}}
{{- printf "%s@%s" $repository $digest -}}
{{- end -}}
{{- end }}

{{- define "agentic-testops.imagePullSecrets" -}}
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
{{ toYaml . }}
{{- end }}
{{- end }}
