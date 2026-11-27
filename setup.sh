#!/usr/bin/env bash
# Prepares the suite quickstart: random secrets for every service, one sign-in realm with a client per app, and one
# administrator of your own who can sign in to every app. Run it once, before `docker compose up -d --build`.
#   ./setup.sh                                   asks for the administrator's name, e-mail and password (not shown)
#   SUITE_ADMIN_USER=pat SUITE_ADMIN_EMAIL=pat@example.org ./setup.sh     asks only for the password
# Writes .env (mode 600) and generated/. It refuses to run twice, because new secrets would not match the data already in
# the volumes; to start over, `docker compose down -v` (this deletes the data), remove .env and generated/, and run it again.
set -euo pipefail
cd "$(dirname "$0")"
command -v openssl >/dev/null || { echo "openssl is needed to make the secrets." >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is needed to write the sign-in realm." >&2; exit 1; }
if [ -e .env ] || [ -d generated ]; then
  echo "This folder is already set up (.env or generated/ exists). See the header of this script to start over." >&2
  exit 1
fi

rand() { openssl rand -hex 24; }
user="${SUITE_ADMIN_USER:-}"
email="${SUITE_ADMIN_EMAIL:-}"
[ -n "$user" ] || { read -r -p "Administrator user name [admin]: " user; user="${user:-admin}"; }
[ -n "$email" ] || { read -r -p "Administrator e-mail: " email; }
[[ "$user" =~ ^[a-z][a-z0-9._-]{1,30}$ ]] || { echo "The user name is lower-case letters, digits, dot, dash or underscore, starting with a letter." >&2; exit 1; }
[[ "$email" == *@*.* ]] || { echo "That does not look like an e-mail address." >&2; exit 1; }
pw="${SUITE_ADMIN_PASSWORD:-}"
if [ -z "$pw" ]; then
  while true; do
    read -r -s -p "Administrator password (at least 12 characters): " pw; echo
    read -r -s -p "Again: " pw2; echo
    [ "$pw" = "$pw2" ] || { echo "The two do not match." >&2; continue; }
    [ "${#pw}" -ge 12 ] || { echo "Use at least 12 characters." >&2; continue; }
    break
  done
fi
[ "${#pw}" -ge 12 ] || { echo "The password needs at least 12 characters." >&2; exit 1; }

umask 077
mkdir generated
{
  echo "# Written by setup.sh. Holds the secrets of this installation: keep it private and back it up with the data."
  echo "SUITE_ADMIN_USER=$user"
  echo "SUITE_ADMIN_EMAIL=$email"
  for v in PG_SUPERUSER_PASSWORD KEEL_PG_MIGRATOR_PASSWORD KEEL_PG_APP_PASSWORD WORKBENCH_PG_PASSWORD MERIDIAN_PG_PASSWORD \
           KEEL_VAULT_ACCESS_KEY KEEL_VAULT_SECRET_KEY KEYCLOAK_ADMIN_PASSWORD \
           KEEL_CLIENT_SECRET WORKBENCH_CLIENT_SECRET BYTEBENCH_CLIENT_SECRET MERIDIAN_CLIENT_SECRET HEARTH_CLIENT_SECRET NIGHTOWL_CLIENT_SECRET; do
    echo "$v=$(rand)"
  done
} > .env
set -a; . ./.env; set +a

# One database server: Keel's least-privilege roles (as in Keel's own quickstart) and a database per app.
cat > generated/00-databases.sql <<SQL
CREATE ROLE keel_migrator LOGIN PASSWORD '$KEEL_PG_MIGRATOR_PASSWORD';
CREATE ROLE keel_app      LOGIN PASSWORD '$KEEL_PG_APP_PASSWORD';
CREATE DATABASE keel OWNER keel_migrator;
REVOKE ALL ON DATABASE keel FROM PUBLIC;
GRANT CONNECT ON DATABASE keel TO keel_app;
CREATE ROLE workbench LOGIN PASSWORD '$WORKBENCH_PG_PASSWORD';
CREATE DATABASE workbench OWNER workbench;
CREATE ROLE meridian LOGIN PASSWORD '$MERIDIAN_PG_PASSWORD';
CREATE DATABASE meridian OWNER meridian;
\connect keel
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER SCHEMA public OWNER TO keel_migrator;
SQL

cat > generated/s3.json <<JSON
{ "identities": [ { "name": "keel-app",
  "credentials": [ { "accessKey": "$KEEL_VAULT_ACCESS_KEY", "secretKey": "$KEEL_VAULT_SECRET_KEY" } ],
  "actions": ["Read:keel-vault", "Write:keel-vault", "List:keel-vault", "Tagging:keel-vault"] } ] }
JSON

# The realm: Keel's template (its roles and the attribute mappers its export-control rules read), without its synthetic
# users, plus one confidential client per app and a suite-admins group. The password travels in the environment only.
SUITE_SETUP_PW="$pw" python3 - <<'PY'
import copy, json, os
e = os.environ
r = json.load(open("realm-template.json"))
r["realm"] = "suite"
r["displayName"] = "Sign in"
keel = next(c for c in r["clients"] if c["clientId"] == "keel-web")
mappers = keel["protocolMappers"]   # us_person, citizenship, org, programs, export_authorizations, cui_categories, roles, keel-api audience
groups_mapper = {"name": "groups", "protocol": "openid-connect", "protocolMapper": "oidc-group-membership-mapper",
                 "config": {"claim.name": "groups", "full.path": "false", "id.token.claim": "true", "access.token.claim": "true", "userinfo.token.claim": "true"}}

def client(client_id, name, port, secret, extra_mappers=()):
    base = f"http://{client_id.split('-')[0]}.localhost:{port}"
    return {
        "clientId": client_id, "name": name, "enabled": True, "publicClient": False, "secret": secret,
        "standardFlowEnabled": True, "directAccessGrantsEnabled": False, "implicitFlowEnabled": False, "fullScopeAllowed": True,
        "redirectUris": [f"{base}/*"], "webOrigins": [base],
        "attributes": {"pkce.code.challenge.method": "S256", "post.logout.redirect.uris": f"{base}/*"},
        "protocolMappers": [groups_mapper, *copy.deepcopy(list(extra_mappers))],
    }

keel_client = client("keel-web", "Keel PLM", 5103, e["KEEL_CLIENT_SECRET"])
keel_client["protocolMappers"] = copy.deepcopy(mappers) + [groups_mapper]
r["clients"] = [
    keel_client,
    client("workbench", "Workbench", 5101, e["WORKBENCH_CLIENT_SECRET"]),
    client("bytebench", "ByteBench", 5102, e["BYTEBENCH_CLIENT_SECRET"]),
    client("meridian", "Meridian", 5104, e["MERIDIAN_CLIENT_SECRET"]),
    client("hearth", "Hearth", 5105, e["HEARTH_CLIENT_SECRET"]),
    client("nightowl", "Night Owl", 5106, e["NIGHTOWL_CLIENT_SECRET"]),
]
r["groups"] = [{"name": "suite-admins"}, {"name": "appsec"}]
r["users"] = [{
    "username": e["SUITE_ADMIN_USER"], "enabled": True, "emailVerified": True,
    "firstName": "Site", "lastName": "Administrator", "email": e["SUITE_ADMIN_EMAIL"],
    "attributes": {"us_person": ["true"], "citizenship": ["USA"], "org": ["IT"], "programs": [], "export_authorizations": [], "cui_categories": ["EXPT", "CTI"]},
    "credentials": [{"type": "password", "value": e["SUITE_SETUP_PW"], "temporary": False}],
    "realmRoles": ["plm-admin", "plm-viewer", "plm-author", "plm-approver"],
    "groups": ["/suite-admins", "/appsec"],
}]
json.dump(r, open("generated/suite-realm.json", "w"), indent=2)
PY

# The containers run as their own users and read these through bind mounts; .env stays mode 600.
chmod 0755 generated
chmod 0644 generated/*
echo
echo "Done. Next:"
echo "  docker compose up -d --build        (the first build takes a while)"
echo "Then sign in as $user:"
echo "  Workbench  http://workbench.localhost:5101     ByteBench  http://bytebench.localhost:5102"
echo "  Keel PLM   http://keel.localhost:5103          Meridian   http://meridian.localhost:5104"
echo "  Hearth     http://hearth.localhost:5105        Night Owl  http://nightowl.localhost:5106"
echo "The sign-in service's console is http://id.localhost:18080 (user admin; password KEYCLOAK_ADMIN_PASSWORD in .env)."
