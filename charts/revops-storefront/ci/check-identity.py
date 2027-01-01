"""Check the mounted files and rollout behavior against the storefront contract."""
import json
from pathlib import Path
import re
import subprocess

import yaml


CHART = Path(__file__).resolve().parents[1]


def render(values, *args):
    return subprocess.run(
        ["helm", "template", "revops", str(CHART), "--namespace", "revops-dev",
         "-f", str(CHART / values), *args],
        capture_output=True, text=True,
    )


def mounted_file(resources, component, path, annotation):
    deployment = next(r for r in resources if r["kind"] == "Deployment"
                      and r["metadata"]["name"].endswith("-" + component))
    template = deployment["spec"]["template"]
    pod = template["spec"]
    container = pod["containers"][0]
    mount = next(m for m in container["volumeMounts"] if m["mountPath"] == path)
    filename = Path(path).name
    assert mount["readOnly"] and mount["subPath"] == filename
    volume = next(v for v in pod["volumes"] if v["name"] == mount["name"])
    config = next(r for r in resources if r["kind"] == "ConfigMap"
                  and r["metadata"]["name"] == volume["configMap"]["name"])
    env = {e["name"]: e["value"] for e in container["env"]}
    checksum = template["metadata"]["annotations"][annotation]
    assert re.fullmatch("[a-f0-9]{64}", checksum)
    return config["data"][filename], env, checksum


def check(values, *args):
    result = render(values, *args)
    result.check_returncode()
    resources = list(yaml.safe_load_all(result.stdout))
    api_path = "/app/config/identity.json"
    api, env, api_hash = mounted_file(resources, "api", api_path, "checksum/identity")
    assert env["REVOPS_IDENTITY_CONFIG"] == api_path
    assert not any(key.startswith("Oidc__") for key in env)
    oidc = json.loads(api)["Oidc"]
    js, env, web_hash = mounted_file(
        resources, "web", "/usr/share/nginx/html/auth-config.js", "checksum/auth-config"
    )
    prefix = "window.__REVOPS_AUTH__ = "
    assert js.startswith(prefix) and js.endswith(";")
    browser = json.loads(js[len(prefix):-1])
    assert browser.keys() <= {"provider", "authority", "clientId", "redirectUri",
                              "scope", "logoutUri", "domain", "resource"}
    assert browser["provider"] == oidc["Provider"]
    assert browser["authority"] == oidc["Authority"]
    assert browser["redirectUri"] == "https://revops.example.invalid/auth/callback"
    assert browser["logoutUri"] == "https://revops.example.invalid/"
    assert browser["scope"] == "openid profile email"
    service = next(r for r in resources if r["kind"] == "Service" and r["metadata"]["name"] == "api")
    assert service["spec"]["ports"][0]["port"] == 8080
    return oidc, browser, env["KEYCLOAK_ORIGIN"], api_hash, web_hash


keycloak = "values-render.yaml"
cognito = "values-cognito.yaml"
api, browser, origin, keycloak_api, keycloak_web = check(keycloak)
assert api["Provider"] == "keycloak" and api["Audience"] == "revops-storefront-api"
assert api["ClientRolesAudience"] == "" and api["AcceptLegacyRoleClaims"] is False
assert browser["clientId"] == "revops-storefront-spa"
assert "resource" not in browser and "domain" not in browser
assert origin == "https://sso.example.invalid"

api, browser, origin, cognito_api, cognito_web = check(cognito)
assert api["Provider"] == "cognito" and api["CognitoClientId"] == browser["clientId"]
assert api["CognitoRequireEmailClaim"] is True
assert api["CognitoGroupRoles"]["revops-team-lead"] == "Team Lead"
assert api["Audience"] == browser["resource"]
assert origin == browser["domain"] == "https://example.auth.us-east-1.amazoncognito.com"
assert keycloak_api != cognito_api and keycloak_web != cognito_web

api, browser, _, api_hash, web_hash = check(cognito, "--set", "identity.cognito.groupRoles.revops-expert=Admin")
assert api_hash != cognito_api and web_hash == cognito_web
api, browser, *_ = check(cognito, "--set", "identity.cognito.resource=,identity.cognito.requireEmailClaim=false")
assert api["Audience"] == "" and "resource" not in browser and api["CognitoRequireEmailClaim"] is False

for values, override in (
    (keycloak, "identity.provider=both"),
    (keycloak, "identity.keycloak.audience="),
    (keycloak, "identity.redirectUri="),
    (keycloak, "web.env.KEYCLOAK_ORIGIN=override"),
    (cognito, "identity.cognito.clientId="),
    (cognito, "identity.cognito.domain="),
    (cognito, "identity.cognito.groupRoles=null"),
    (cognito, "identity.cognito.groupRoles.revops-admin=Unknown"),
):
    assert render(values, "--set", override).returncode != 0, override
print("RevOps identity checks passed for Keycloak and Cognito.")
