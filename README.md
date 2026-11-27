# The suite, on one machine

Six free, open-source apps for running a defense contractor, behind one sign-in:

| App | What it's for | Address |
| --- | --- | --- |
| **Workbench** | ERP for government contractors: projects, contracts and CLINs, DCAA timesheets, billing, EVM, HR, purchasing | http://workbench.localhost:5101 |
| **ByteBench** | Software projects: issues, git hosting, code review, CI | http://bytebench.localhost:5102 |
| **Keel PLM** | Product record under export control: parts, BOMs, documents, change control, e-signatures | http://keel.localhost:5103 |
| **Meridian** | Systems engineering: SysML models, requirements and traceability | http://meridian.localhost:5104 |
| **Hearth** | AI assistant over all of them, on your own models | http://hearth.localhost:5105 |
| **Night Owl** | Application security: code, dependency and secrets scanning, SBOMs, STIG checklists | http://nightowl.localhost:5106 |

Sign-in for all of them is one Keycloak realm (`suite`) at http://id.localhost:18080.

This folder is a **quickstart** for trying the suite and for development: plain HTTP on `*.localhost` addresses, one
database server, no TLS. To run an app in production, follow that app's own deployment guide.

Workbench runs in its Development mode here, with sample projects and people to look around with: in Production it refuses
to start on plain HTTP (it checks for an HTTPS identity provider, TLS and encrypted keys), which is what you want. A TLS
version of this bundle, where every app runs in Production, is the next step.

## Start

Put this folder next to the six apps' repositories:

```
suite/  Workbench/  ByteBench/  Keel-PLM/  meridian/  hearth/  Night-Owl/
```

```bash
./setup.sh                      # once: random secrets, the sign-in realm and your administrator
docker compose up -d --build    # the first build takes a while
```

Then open any app and choose the company sign-in. Your administrator account works everywhere:

- **Workbench**: you are the bootstrap administrator (your e-mail). Invite other people from Admin › Users.
- **ByteBench**: members of the Keycloak group `suite-admins` are ByteBench administrators.
- **Keel PLM**: your account holds `plm-admin`, `plm-author`, `plm-approver` and `plm-viewer`, is a U.S. person and holds the
  `EXPT` and `CTI` CUI categories. Set each person's export-control attributes in Keycloak (Users › Attributes).
- **Meridian**: you are an administrator (`Meridian:Admins`).
- **Hearth**: you are the owner. Everyone else who signs in gets their own Hearth. Add a model server in Hearth's settings.
- **Night Owl**: members of the Keycloak group `appsec` may use the dashboard. Scans run with the `nightowl` CLI.

Add people in the Keycloak console (http://id.localhost:18080, user `admin`, password `KEYCLOAK_ADMIN_PASSWORD` in `.env`).

## Why `*.localhost`

Every app has to see the sign-in service at the same address your browser uses, or tokens won't match. Browsers resolve
any `*.localhost` name to this computer; inside the containers, `id.localhost` is pointed at the host (`extra_hosts`). Each
app also has its own host name, so their cookies stay apart.

## Start over

```bash
docker compose down -v    # deletes all data
rm -rf .env generated
./setup.sh
```
