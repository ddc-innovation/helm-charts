{{- define "revops.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "revops.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name (include "revops.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "revops.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | quote }}
app.kubernetes.io/name: {{ include "revops.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "revops.apiSelector" -}}
app.kubernetes.io/name: {{ include "revops.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: api
{{- end -}}

{{- define "revops.webSelector" -}}
app.kubernetes.io/name: {{ include "revops.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: web
{{- end -}}

{{- define "revops.apiImage" -}}
{{- $image := .Values.api.image -}}
{{- required "api.image.repository is required when deployment.enabled=true" $image.repository -}}{{- if $image.tag -}}:{{ $image.tag }}{{- end -}}@{{ required "api.image.digest is required when deployment.enabled=true" $image.digest }}
{{- end -}}

{{- define "revops.webImage" -}}
{{- $image := .Values.web.image -}}
{{- required "web.image.repository is required when deployment.enabled=true" $image.repository -}}{{- if $image.tag -}}:{{ $image.tag }}{{- end -}}@{{ required "web.image.digest is required when deployment.enabled=true" $image.digest }}
{{- end -}}

{{- define "revops.keyRingClaim" -}}
{{- if .Values.api.keyRing.existingClaim -}}{{ .Values.api.keyRing.existingClaim }}{{- else -}}{{ include "revops.fullname" . }}-keys{{- end -}}
{{- end -}}

{{- define "revops.apiServiceAccount" -}}
{{- default (printf "%s-api" (include "revops.fullname" .)) .Values.api.serviceAccount.name -}}
{{- end -}}

{{- define "revops.validate" -}}
{{- if .Values.deployment.enabled -}}
{{- $_ := required "api.existingSecret is required" .Values.api.existingSecret -}}
{{- $_ := required "api.env.Cors__AllowedOrigins__0 is required" (index .Values.api.env "Cors__AllowedOrigins__0") -}}
{{- range $key, $_ := .Values.api.env -}}
{{- if or (hasPrefix "oidc__" (lower $key)) (hasPrefix "oidc:" (lower $key)) (eq (upper $key) "REVOPS_IDENTITY_CONFIG") -}}
{{- fail "Configure authentication under identity instead of api.env" -}}
{{- end -}}
{{- end -}}
{{- if hasKey .Values.web.env "KEYCLOAK_ORIGIN" -}}
{{- fail "KEYCLOAK_ORIGIN is derived from identity and cannot be set in web.env" -}}
{{- end -}}
{{- if hasKey .Values.web.env "SHAREPOINT_TENANT_HOST" -}}
{{- fail "Set api.env.SharePoint__TenantHost only; web SHAREPOINT_TENANT_HOST derives from it" -}}
{{- end -}}
{{- if not (regexMatch "^sha256:[a-f0-9]{64}$" .Values.api.image.digest) -}}
{{- fail "api.image.digest must be a sha256 digest" -}}
{{- end -}}
{{- if not (regexMatch "^sha256:[a-f0-9]{64}$" .Values.web.image.digest) -}}
{{- fail "web.image.digest must be a sha256 digest" -}}
{{- end -}}
{{- range $secretKey := list "ConnectionStrings__RevOps" "RevOps__PublicIdPrefixSalt" "StackAI__ApiToken" "SharePoint__ClientCertificatePassword" "SharePoint__ClientCertificateBase64" -}}
{{- if hasKey $.Values.api.env $secretKey -}}
{{- fail (printf "%s must be supplied through api.existingSecret, not api.env" $secretKey) -}}
{{- end -}}
{{- end -}}
{{- if ne (int .Values.api.service.port) 8080 -}}
{{- fail "api.service.port must be 8080 because the shipped Nginx image proxies to api:8080" -}}
{{- end -}}
{{- if and (gt (int .Values.api.replicaCount) 1) (not .Values.api.keyRing.multiReplicaShared) -}}
{{- fail "api.replicaCount > 1 requires a tested shared key ring and api.keyRing.multiReplicaShared=true" -}}
{{- end -}}
{{- if and (gt (int .Values.api.replicaCount) 1) (not .Values.api.keyRing.existingClaim) -}}
{{- fail "api.replicaCount > 1 requires api.keyRing.existingClaim on a shared RWX filesystem" -}}
{{- end -}}
{{- if and (not .Values.api.keyRing.createClaim) (not .Values.api.keyRing.existingClaim) -}}
{{- fail "Set api.keyRing.existingClaim or api.keyRing.createClaim=true" -}}
{{- end -}}
{{- if and .Values.ingress.enabled (not .Values.ingress.host) -}}
{{- fail "ingress.host is required when ingress.enabled=true" -}}
{{- end -}}
{{- end -}}
{{- end -}}
