{{/* The API and browser share the issuer and SPA client. The Cognito hosted
     domain is a separate origin used only for browser requests. */}}
{{- define "revops.identity.validate" -}}
{{- $identity := .Values.identity -}}
{{- $provider := $identity.provider -}}
{{- if not (has $provider (list "keycloak" "cognito")) -}}
  {{- fail "identity.provider must be keycloak or cognito" -}}
{{- end -}}
{{- $settings := index $identity $provider -}}
{{- if not (kindIs "map" $settings) -}}
  {{- fail (printf "identity.%s must be a map" $provider) -}}
{{- end -}}
{{- range $name, $value := dict "identity.redirectUri" $identity.redirectUri (printf "identity.%s.authority" $provider) $settings.authority -}}
  {{- if not (and (kindIs "string" $value) (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[^[:space:]?#]*)?$" $value)) -}}
    {{- fail (printf "%s must be an absolute HTTPS URL" $name) -}}
  {{- end -}}
{{- end -}}
{{- if and $identity.logoutUri (not (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[^[:space:]?#]*)?$" $identity.logoutUri)) -}}
  {{- fail "identity.logoutUri must be an absolute HTTPS URL when supplied" -}}
{{- end -}}
{{- if not (and (kindIs "string" $settings.clientId) (trim $settings.clientId)) -}}
  {{- fail (printf "identity.%s.clientId is required" $provider) -}}
{{- end -}}
{{- if not (and (kindIs "string" $identity.scope) (has "openid" (splitList " " $identity.scope))) -}}
  {{- fail "identity.scope must contain openid" -}}
{{- end -}}
{{- if eq $provider "keycloak" -}}
  {{- if not (and (kindIs "string" $settings.audience) (trim $settings.audience)) -}}
    {{- fail "identity.keycloak.audience is required" -}}
  {{- end -}}
  {{- if not (and (kindIs "string" $settings.clientRolesAudience) (kindIs "bool" $settings.acceptLegacyRoleClaims)) -}}
    {{- fail "identity.keycloak.clientRolesAudience must be a string and acceptLegacyRoleClaims must be a boolean" -}}
  {{- end -}}
{{- else -}}
  {{- if not (and (kindIs "string" $settings.domain) (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?/?$" $settings.domain)) -}}
    {{- fail "identity.cognito.domain must be an HTTPS origin" -}}
  {{- end -}}
  {{- if not (and (kindIs "string" $settings.resource) (or (eq $settings.resource "") (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[^[:space:]?#]*)?$" $settings.resource))) -}}
    {{- fail "identity.cognito.resource must be empty or an absolute HTTPS URL" -}}
  {{- end -}}
  {{- if not (kindIs "bool" $settings.requireEmailClaim) -}}
    {{- fail "identity.cognito.requireEmailClaim must be a boolean" -}}
  {{- end -}}
  {{- if not (and (kindIs "map" $settings.groupRoles) $settings.groupRoles) -}}
    {{- fail "identity.cognito.groupRoles must map at least one group to a RevOps role" -}}
  {{- end -}}
  {{- range $group, $role := $settings.groupRoles -}}
    {{- if or (not (trim $group)) (not (has $role (list "Growth" "Team Lead" "Expert" "Finance" "Admin"))) -}}
      {{- fail "identity.cognito.groupRoles requires exact group names and roles Growth, Team Lead, Expert, Finance or Admin" -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end -}}

{{- define "revops.identity.api" -}}
{{- include "revops.identity.validate" . -}}
{{- $identity := .Values.identity -}}
{{- $settings := index $identity $identity.provider -}}
{{- $oidc := dict "Provider" $identity.provider "Authority" (trimSuffix "/" $settings.authority) "RequireHttpsMetadata" true -}}
{{- if eq $identity.provider "cognito" -}}
  {{- $_ := set $oidc "Audience" $settings.resource -}}
  {{- $_ := set $oidc "CognitoClientId" $settings.clientId -}}
  {{- $_ := set $oidc "CognitoRequireEmailClaim" $settings.requireEmailClaim -}}
  {{- $_ := set $oidc "CognitoGroupRoles" $settings.groupRoles -}}
{{- else -}}
  {{- $_ := set $oidc "Audience" $settings.audience -}}
  {{- $_ := set $oidc "ClientRolesAudience" $settings.clientRolesAudience -}}
  {{- $_ := set $oidc "AcceptLegacyRoleClaims" $settings.acceptLegacyRoleClaims -}}
{{- end -}}
{{- dict "Oidc" $oidc | mustToPrettyJson -}}
{{- end -}}

{{- define "revops.identity.browser" -}}
{{- include "revops.identity.validate" . -}}
{{- $identity := .Values.identity -}}
{{- $settings := index $identity $identity.provider -}}
{{- $browser := dict "provider" $identity.provider "authority" (trimSuffix "/" $settings.authority) "clientId" $settings.clientId "redirectUri" $identity.redirectUri "scope" $identity.scope -}}
{{- if $identity.logoutUri -}}
  {{- $_ := set $browser "logoutUri" $identity.logoutUri -}}
{{- end -}}
{{- if eq $identity.provider "cognito" -}}
  {{- $_ := set $browser "domain" (trimSuffix "/" $settings.domain) -}}
  {{- if $settings.resource -}}
    {{- $_ := set $browser "resource" $settings.resource -}}
  {{- end -}}
{{- end -}}
window.__REVOPS_AUTH__ = {{ $browser | mustToJson }};
{{- end -}}

{{- define "revops.identity.tokenOrigin" -}}
{{- include "revops.identity.validate" . -}}
{{- $identity := .Values.identity -}}
{{- $settings := index $identity $identity.provider -}}
{{- $endpoint := $settings.authority -}}
{{- if eq $identity.provider "cognito" -}}
  {{- $endpoint = $settings.domain -}}
{{- end -}}
{{- $url := urlParse $endpoint -}}
{{- printf "%s://%s" $url.scheme $url.host -}}
{{- end -}}
