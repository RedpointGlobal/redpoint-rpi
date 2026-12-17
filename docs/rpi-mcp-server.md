![redpoint_logo](../chart/images/redpoint.png)
# RPI MCP Server

[< Back to Home](../README.md)

The **RPI MCP Server** lets MCP clients such as Claude Code, Claude Desktop, VS Code and Cursor work with RPI. Each user signs in as themselves, so every call runs with their RPI permissions.

An identity administrator prepares sign-in, a Kubernetes administrator deploys the tool server and gives users its connection details, and each user then connects their own client.

---

<details>
<summary><strong style="font-size:1.25em;">Prepare sign-in (identity administrators)</strong></summary>

Follow the part for how users sign in to RPI.

### Microsoft Entra ID

With `MicrosoftEntraID.enabled: true`, the tool server needs its own app registration. The Interaction API and client registrations stay as they are.

1. Register a new single tenant application, for example `rpi-mcp`.
2. In **Manifest**, set `api.requestedAccessTokenVersion` to `2`. Do this before the next step.
3. In **Expose an API**, set the **Application ID URI** to the MCP endpoint, `https://<mcp-host>/mcp`, exactly, with no trailing slash.
4. In **Expose an API**, add the scope `MCP.Access`, consent by **Admins and users**, state **Enabled**.
5. In **Authentication**, add the **Mobile and desktop applications** platform with the redirect URIs of the clients your users connect with, and set **Allow public client flows** to **Yes**.

   | Client | Redirect URI |
   |---|---|
   | Claude Code, Cursor, Claude Desktop | `http://localhost/callback` |
   | VS Code | `http://127.0.0.1:33418/` |

6. In **Certificates & secrets**, add the tool server's credential. It follows `secretsManagement.provider`.
   - `sdk`: on **Federated credentials**, add the scenario **Kubernetes accessing Azure resources** with your cluster's issuer URL, your namespace and the service account `rpi-mcpserver`. The cluster needs the OIDC issuer and Workload Identity enabled.
   - `kubernetes` or `csi`: create a client secret. It goes in the standard RPI Secret as `RPI_MCP_Entra_Client_Secret` ([Secrets Management](secrets-management.md)).
7. In **API permissions**, choose **Add a permission** > **My APIs** and add `rpi-mcp` > `MCP.Access` and the Interaction API registration's `Interaction.Clients`, both delegated, then **Grant admin consent**.

Give the Kubernetes administrator the `rpi-mcp` application ID and, with `kubernetes` or `csi`, the client secret. Users connect with the application ID as their client ID.

### Okta

RPI must already sign in with Okta. If it does not, set it up first with [Single Sign-On](single-sign-on.md), **Okta: set up from start to finish**. Every step below is in the Okta Admin Console.

1. **Choose the client MCP users sign in with.** Use RPI's own Okta application, or create a separate one as in [Single Sign-On](single-sign-on.md) step 1, for example `rpi-mcp`. Either way it is public (no client secret) with Authorization Code, Refresh Token and PKCE. A separate application also needs its users allowed (Single Sign-On step 2).
2. **Allow it on the authorization server** RPI uses (**Security** > **API** > **Authorization Servers**):
   - **Access Policies:** a policy assigned to this client, with a rule allowing **Authorization Code** and **Refresh Token**.
   - **Claims:** `email` (`user.email`) and `preferred_username` (`user.login`) in the **Access Token**. An RPI already signing in with Okta has these. RPI rejects a token without them.
3. **Add the clients' addresses to its Sign-in redirect URIs.** Okta compares a redirect address exactly, port included. Add the address of every client your users connect with:

   | Client | Sign-in redirect URI |
   |---|---|
   | Claude Code | `http://localhost:8765/callback` |
   | Claude Desktop | `http://localhost:3335/callback` |
   | Cursor | `http://localhost:8787/callback` |
   | VS Code | `http://127.0.0.1:33418/` |

   Put them under **Sign-in redirect URIs**, not **Sign-out redirect URIs**.

Users connect with this application's Client ID as their client ID.

### Keycloak

1. In the realm RPI signs in to (`OpenIdProviders.realm`, or `redpoint-mercury` with Smart Activation), create a public client (no client secret) with the authorization code flow and PKCE, for example `rpi-mcp`.
2. Add the redirect URIs from the Okta table above.
3. Allow the scopes `openid`, `profile`, `email` and `offline_access`.
4. Issue its access tokens with RPI's `OpenIdProviders.audience` (`redpoint_dcc_internal` with Smart Activation) by adding an audience mapper.

Users connect with this client's ID as their client ID.

### RPI Authentication (native)

Users request their own RPI token with their RPI username and password through an Integration API OAuth client registered in RPI. Give them the client's ID and secret.

</details>

<details>
<summary><strong style="font-size:1.25em;">Deploy the service (Kubernetes administrators)</strong></summary>

### 1. Enable the tool server

Add this to your overrides.

```yaml
redpointAI:
  mcp:
    enabled: true
    defaultClientId: <rpi-tenant-guid>

ingress:
  hosts:
    mcpserver: <mcp-host>
```

- `defaultClientId` is the ID (GUID) of your RPI tenant. The tool server serves only this tenant.
- `ingress.hosts.mcpserver` is the hostname the tool server is published on, for example `my-dev-mcp`.

Then set the sign-in values in step 2.

### 2. Sign-in values

**Microsoft Entra ID.** Add the `rpi-mcp` application ID to your overrides.

```yaml
redpointAI:
  mcp:
    auth:
      entraAppId: <rpi-mcp-application-id>
```

With `kubernetes` or `csi`, add the client secret to the standard RPI Secret as `RPI_MCP_Entra_Client_Secret`, and renew it before it expires. With `sdk`, the tool server needs no secret. It requires `global.deployment.platform: azure` and `cloudIdentity.serviceAccount.mode: per-service`.

**Okta or Keycloak.** RPI must sign in with the provider, and Microsoft Entra ID must be off. The tool server needs no value of its own.

```yaml
MicrosoftEntraID:
  enabled: false

OpenIdProviders:
  enabled: true
  name: Okta                # Okta or keycloak, exactly as written
  authorizationHost: <authorization-host>
  realm: <realm>            # keycloak only
  clientID: <rpi-client-id>
  audience: <audience>
  redirectURL: https://<interactionapi-host>/
```

[Single Sign-On](single-sign-on.md) explains each value.

**RPI Authentication (native).** No sign-in value is needed.

### Authoring tools (optional)

The tool server is read only by default. To let users create, change and delete audiences and selection rules, add this to your overrides. Each change runs as the signed in user and RPI allows only what that user's permissions allow.

```yaml
redpointAI:
  mcp:
    writeTools:
      enabled: true
```

### 3. Restart after a sign-in provider change

The tool server reads RPI's sign-in providers when it starts. Restart it whenever they change:

```bash
kubectl rollout restart deployment/rpi-mcpserver -n <namespace>
```

With an OpenID provider, `https://<mcp-host>/health` then shows `"auth": {"status": "ok", "provider": "openid"}`.

### 4. Retrieve the endpoint and hand it over

```bash
kubectl get ingress rpi-mcpserver -n <namespace> -o jsonpath='{.spec.rules[0].host}'
```

The MCP endpoint is `https://<host>/mcp`. Opening `https://<host>/health` returns `"status":"ok"` when the tool server is running.

Give each user the MCP endpoint, `https://<host>/mcp`, and:

- with Entra ID, Okta or Keycloak, the client ID from **Prepare sign-in**
- with RPI Authentication (native), the Integration API address, `https://<integration-api-host>` (the host set in `ingress.hosts.integration`), and the OAuth client ID and secret from **Prepare sign-in**

**Troubleshooting**

| Symptom | Fix |
|---|---|
| `helm upgrade` fails naming a value | Set the value named in the message |
| `helm upgrade` fails because Microsoft Entra ID and an OpenID provider are both enabled | Turn one off (step 2) |
| `/mcp` returns 503 | A required setting is missing. `/health` names it |
| `/health` shows `"mask": {"status": "unreachable"}` and `"version": {"status": "unknown"}` | Known issue, no action needed. See **Known issues** |
| Users connect but every tool returns 401 | `defaultClientId` names a tenant that does not exist on this cluster. Set it to one that does |
| Sign-in fails with `AADSTS50011` | Add the client's redirect URI to `rpi-mcp` (Prepare sign-in, Entra step 5) |
| Tools return 403 naming `Interaction.Clients` | Grant admin consent on `rpi-mcp` (Prepare sign-in, Entra step 7) |
| `/health` shows a provider RPI no longer uses | Restart the tool server (step 3) |
| Okta shows a 400 about `redirect_uri` | Add the client's exact address to **Sign-in redirect URIs** (Prepare sign-in, Okta step 3) |
| Okta shows "You are not allowed to access this app" | Allow the user on the application (Single Sign-On, Okta step 2) |
| The Okta System Log shows `no_matching_policy` | Add an access policy for the client on the authorization server (Prepare sign-in, Okta step 2) |
| Every tool returns 401 and the Integration API log reads "carries neither a username nor an email claim" | Add the `email` and `preferred_username` access token claims (Prepare sign-in, Okta step 2) |
| Every tool returns 401 and the Integration API log reads "does not match an RPI user" | The user signed in with an Okta account that has no RPI user, often one the browser was already signed in to. Sign out of Okta, clear the client's sign-in and sign in again, or set that account up in RPI |

</details>

<details>
<summary><strong style="font-size:1.25em;">Connect your MCP client (users)</strong></summary>

The MCP endpoint is reachable only from your organization's network. Connect from that network or its VPN.

Before you start, get the connection details from your administrator.

- **OpenID providers** (Microsoft Entra ID, Okta, Keycloak): the MCP endpoint and a client ID. Follow **OpenID providers** below.
- **RPI Authentication (native)**: the MCP endpoint, the Integration API address and an OAuth client ID and secret. You also need your RPI username and password. Follow **RPI Authentication (native)** below.

In the examples, replace `<mcp-host>` with the host of the MCP endpoint and `<client-id>` with the client ID.

### OpenID providers

<details>
<summary><strong>Claude Code</strong></summary>

If Claude Code is not installed yet, install it, open a new terminal and run `claude` once to sign in.

```bash
# macOS and Linux
curl -fsSL https://claude.ai/install.sh | bash
```

```powershell
# Windows
irm https://claude.ai/install.ps1 | iex
```

Add the server with the client ID for your provider.

Microsoft Entra ID, with the `rpi-mcp` application ID:

```bash
claude mcp add --transport http -s user rpi https://<mcp-host>/mcp --client-id <rpi-mcp-application-id> --callback-port 8765
```

Okta, with the Okta application's Client ID:

```bash
claude mcp add --transport http -s user rpi https://<mcp-host>/mcp --client-id <okta-client-id> --callback-port 8765
```

Keycloak, with the Keycloak client ID, for example `rpi-mcp`:

```bash
claude mcp add --transport http -s user rpi https://<mcp-host>/mcp --client-id <keycloak-client-id> --callback-port 8765
```

Start Claude Code, open `/mcp`, select `rpi` and choose **Authenticate**. Sign in in the browser window that opens. `rpi` then shows as connected.

Sign in with the account you use for RPI. If the browser is already signed in to the provider with another account, sign out of it first. To sign in again, open `/mcp`, select `rpi` and clear its authentication.

</details>

<details>
<summary><strong>Claude Desktop</strong></summary>

Claude Desktop connects through `mcp-remote`, which needs [Node.js](https://nodejs.org).

Open **Settings** > **Developer** > **Edit Config**, and add `rpi` under `mcpServers` in `claude_desktop_config.json`.

```json
{
  "mcpServers": {
    "rpi": {
      "command": "npx",
      "args": [
        "-y",
        "mcp-remote@0.17.4",
        "https://<mcp-host>/mcp",
        "3335",
        "--host",
        "localhost",
        "--callback-path",
        "/callback",
        "--static-oauth-client-info",
        "{\"client_id\":\"<client-id>\"}"
      ]
    }
  }
}
```

Restart Claude Desktop and sign in in the browser window that opens. `rpi` then shows under the tools in a new chat.

</details>

<details>
<summary><strong>VS Code</strong></summary>

Use a current VS Code (**Help** > **Check for Updates**). Older releases ignore `oauth.clientId`, and sign-in fails with `invalid_client`.

Open the Command Palette, run **MCP: Open User Configuration**, and add `rpi` under `servers` in `mcp.json`.

```json
{
  "servers": {
    "rpi": {
      "type": "http",
      "url": "https://<mcp-host>/mcp",
      "oauth": {
        "clientId": "<client-id>"
      }
    }
  }
}
```

Select **Start** above `rpi` in `mcp.json` and sign in in the browser window that opens. The tools are then available to GitHub Copilot in agent mode.

</details>

<details>
<summary><strong>Cursor Desktop and Cursor CLI</strong></summary>

Cursor Desktop and the Cursor CLI (`grok` in newer releases, `cursor-agent` in earlier ones) read `~/.cursor/mcp.json` (`%USERPROFILE%\.cursor\mcp.json` on Windows). Add `rpi` under `mcpServers`.

```json
{
  "mcpServers": {
    "rpi": {
      "url": "https://<mcp-host>/mcp",
      "auth": {
        "CLIENT_ID": "<client-id>",
        "scopes": ["https://<mcp-host>/mcp/MCP.Access", "offline_access"]
      }
    }
  }
}
```

With Okta or Keycloak, use `"scopes": ["openid", "profile", "email", "offline_access"]`.

- **Cursor Desktop:** open **Customize** > **MCPs**, select **Connect** on `rpi` and sign in in the browser window that opens.
- **Cursor CLI:** in `grok`, open `/mcps`, select `rpi` and press `i` to sign in. With `cursor-agent`, run `cursor-agent mcp login rpi`.

</details>

### RPI Authentication (native)

With RPI Authentication (native), your client sends an RPI token that a script requests with your username and password. Claude Code requests it on every connect. VS Code, Cursor and Claude Desktop read it from a file through `mcp-remote`, which needs [Node.js](https://nodejs.org), and you refresh the file when the token expires.

<details>
<summary><strong>1. Save your details (macOS and Linux)</strong></summary>

Keep the single quotes around each value.

```bash
mkdir -p ~/.rpi-mcp && chmod 700 ~/.rpi-mcp
cat > ~/.rpi-mcp/credentials <<'EOF'
INTEGRATION_API='https://<integration-api-host>'
CLIENT_ID='<oauth-client-id>'
CLIENT_SECRET='<oauth-client-secret>'
RPI_USER='<rpi-username>'
RPI_PASSWORD='<rpi-password>'
EOF
chmod 600 ~/.rpi-mcp/credentials
```

Create the scripts.

```bash
cat > ~/.rpi-mcp/token.sh <<'EOF'
#!/usr/bin/env bash
source "$HOME/.rpi-mcp/credentials"
curl -s -X POST "$INTEGRATION_API/connect/token" \
  --data-urlencode "grant_type=password" \
  --data-urlencode "username=$RPI_USER" \
  --data-urlencode "password=$RPI_PASSWORD" \
  --data-urlencode "client_id=$CLIENT_ID" \
  --data-urlencode "client_secret=$CLIENT_SECRET" \
  | sed -n 's/.*"access_token" *: *"\([^"]*\)".*/\1/p'
EOF
cat > ~/.rpi-mcp/headers.sh <<'EOF'
#!/usr/bin/env bash
printf '{"Authorization":"Bearer %s"}' "$("$HOME/.rpi-mcp/token.sh")"
EOF
cat > ~/.rpi-mcp/refresh.sh <<'EOF'
#!/usr/bin/env bash
umask 077
printf 'Authorization: Bearer %s\n' "$("$HOME/.rpi-mcp/token.sh")" > "$HOME/.rpi-mcp/headers.txt"
EOF
chmod 700 ~/.rpi-mcp/*.sh
```

Check it. It must print a token after `Bearer`.

```bash
~/.rpi-mcp/headers.sh
```

</details>

<details>
<summary><strong>1. Save your details (Windows)</strong></summary>

In PowerShell:

```powershell
$Dir = Join-Path $HOME ".rpi-mcp"
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
[ordered]@{
  IntegrationApi = "https://<integration-api-host>"
  ClientId       = "<oauth-client-id>"
  ClientSecret   = "<oauth-client-secret>"
  Username       = "<rpi-username>"
  Password       = "<rpi-password>"
} | ConvertTo-Json | Set-Content (Join-Path $Dir "credentials.json")
```

Create the scripts.

```powershell
@'
$c = Get-Content (Join-Path $HOME ".rpi-mcp\credentials.json") | ConvertFrom-Json
$body = @{ grant_type = "password"; username = $c.Username; password = $c.Password; client_id = $c.ClientId; client_secret = $c.ClientSecret }
(Invoke-RestMethod -Method Post -Uri "$($c.IntegrationApi)/connect/token" -Body $body).access_token
'@ | Set-Content (Join-Path $Dir "token.ps1")
@'
$token = & (Join-Path $HOME ".rpi-mcp\token.ps1")
@{ Authorization = "Bearer $token" } | ConvertTo-Json -Compress
'@ | Set-Content (Join-Path $Dir "headers.ps1")
@'
$token = & (Join-Path $HOME ".rpi-mcp\token.ps1")
"Authorization: Bearer $token" | Set-Content (Join-Path $HOME ".rpi-mcp\headers.txt")
'@ | Set-Content (Join-Path $Dir "refresh.ps1")
```

Check it. It must print a token after `Bearer`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dir "headers.ps1")
```

</details>

<details>
<summary><strong>2. Claude Code</strong></summary>

Install Claude Code as shown under **OpenID providers**, then add the server.

```bash
# macOS and Linux
claude mcp add-json -s user rpi '{"type":"http","url":"https://<mcp-host>/mcp","headersHelper":"'"$HOME"'/.rpi-mcp/headers.sh"}'
```

```powershell
# Windows
$Helper = Join-Path $HOME ".rpi-mcp\headers.ps1"
$Config = @{ type = "http"; url = "https://<mcp-host>/mcp"; headersHelper = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$Helper`"" } | ConvertTo-Json -Compress
if ($PSVersionTable.PSVersion.Major -lt 7) { $Config = $Config.Replace('"', '\"') }
claude mcp add-json -s user rpi $Config
```

Start Claude Code and open `/mcp`. `rpi` shows as connected.

</details>

<details>
<summary><strong>2. VS Code, Cursor and Claude Desktop</strong></summary>

Write the token file.

```bash
# macOS and Linux
~/.rpi-mcp/refresh.sh
```

```powershell
# Windows
powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $HOME ".rpi-mcp\refresh.ps1")
```

Add `rpi` to your client's configuration with the full path of the token file, without `~` or `$HOME`: `/Users/<you>/.rpi-mcp/headers.txt` on macOS, `/home/<you>/.rpi-mcp/headers.txt` on Linux, `C:\\Users\\<you>\\.rpi-mcp\\headers.txt` on Windows.

- **VS Code:** run **MCP: Open User Configuration** and add under `servers`:

  ```json
  {
    "servers": {
      "rpi": {
        "type": "stdio",
        "command": "npx",
        "args": ["-y", "mcp-remote@0.17.4", "https://<mcp-host>/mcp", "--header-file", "<token-file-path>"]
      }
    }
  }
  ```

- **Cursor** (`~/.cursor/mcp.json`) and **Claude Desktop** (**Settings** > **Developer** > **Edit Config**): add under `mcpServers`:

  ```json
  {
    "mcpServers": {
      "rpi": {
        "command": "npx",
        "args": ["-y", "mcp-remote@0.17.4", "https://<mcp-host>/mcp", "--header-file", "<token-file-path>"]
      }
    }
  }
  ```

When calls return 401, the token has expired. Run the refresh script, then restart `rpi`: select **Restart** above it in VS Code's `mcp.json`, turn it off and on in Cursor's **Customize** > **MCPs**, or restart Claude Desktop.

</details>

**Troubleshooting**

| Symptom | Fix |
|---|---|
| Sign-in shows `AADSTS50011` or a redirect URI error | Your client's redirect URI is not registered. Ask your administrator to add it |
| VS Code sign-in shows `invalid_client` | Update VS Code (**Help** > **Check for Updates**), then select **Start** above `rpi` again |
| Every call returns 401 | Your sign-in expired or was revoked. Sign in again from your client. With RPI Authentication (native), run the refresh script and restart `rpi` |
| The header check prints nothing after `Bearer` | The token request failed. Check the Integration API address, the OAuth client and your password in the credentials file |
| A tool refuses another tenant | The tool server serves one tenant only. Leave the tenant out of the request |
| A tool says your role is not permitted | RPI denied the call. Ask an RPI administrator for the permission |

</details>

<details>
<summary><strong style="font-size:1.25em;">Known issues</strong></summary>

**`/health` shows the endpoint mask as unreachable and the version as unknown**

```json
"mask": {"status": "unreachable", "maskedCount": 0},
"version": {"status": "unknown", "instance": null, "builtAgainst": "7.9"}
```

At startup the tool server reads the Integration API's list of endpoints to hide tools this RPI build does not serve and to check the RPI version. It waits 10 seconds for that list, and RPI 7.9 takes longer to send it. The tool server then offers its full RPI 7.9 tool set, which matches this release.

Sign-in and tools work normally, and no action is needed. The top-level `"status": "ok"` is the health signal, and `mask` and `version` are informational. A later tool server release loads the list in the background.

</details>
