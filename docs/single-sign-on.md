![redpoint_logo](../chart/images/redpoint.png)
# Single Sign-On (SSO)

[< Back to Home](../README.md)

RPI supports single sign-on through two authentication methods:

- **Microsoft Entra ID** (formerly Azure AD): recommended for Azure customers. Native integration with Microsoft identity for secure access and single sign-on.
- **OpenID Connect (OIDC)**: for organizations using an external identity provider such as Keycloak or Okta.

For a full reference of all configurable keys, see the [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) **Reference** tab.

---

<details>
<summary><strong style="font-size:1.25em;">Microsoft Entra ID</strong></summary>

### Prerequisites

Before enabling Entra ID in the Helm chart, you need to register two applications in Microsoft Entra ID. You can do this via the **Azure CLI** (recommended) or manually through the **Azure Portal**.

### Option A: Azure CLI (Recommended)

Use the [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) **Automate** tab > **Entra ID Setup** to generate and download a setup script. The script creates both app registrations using the Azure CLI and outputs the exact Helm values at the end.

### Option B: Azure Portal

#### 1. Register the Interaction Client

1. In the Azure Portal, navigate to **Microsoft Entra ID** > **App registrations**
2. Click **New registration**
3. Name the app `interaction-client` and note the **Client ID** and **Tenant ID**
4. Go to the **Authentication** section
5. Under **Redirect URIs**, add a new entry of type **Mobile & Desktop** with the value:
   ```
   ms-appx-web://Microsoft.AAD.BrokerPlugin/{Client ID}
   ```
   Replace `{Client ID}` with the Application ID from the `interaction-client` app registration.

#### 2. Register the Interaction API

1. Create another **New registration**
2. Name the app `interaction-api` and note the **Client ID** and **Tenant ID**
3. Select **Add Application ID URI**, then create a custom scope named `Interaction.Clients`:
   - **Name/Description:** Access RPI
   - **Who can consent:** Admins and users
4. Under **Authorized client applications**, add the Interaction Client's **Client ID**

### Generate Your Overrides

Once you have the Client ID, API ID, and Tenant ID from either method above, go to the [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) **Generate** tab > **Step 8: Services** > **Microsoft Entra ID** and enter these values. They will be included in your generated `overrides.yaml` automatically.

> **Important:** Complete the Entra ID app registrations **before** generating your overrides so you have the required IDs ready.

> **Note:** To sign in with Microsoft Entra ID, each RPI user account must use the same email address as their Entra ID username (e.g., `first.last@example.com`).

For all available `MicrosoftEntraID` configuration keys, see the [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) **Reference** tab.


</details>

<details>
<summary><strong style="font-size:1.25em;">OpenID Connect (OIDC)</strong></summary>

RPI supports any OpenID Connect-compliant identity provider. The chart includes built-in templates for **Keycloak** and **Okta**.

With Okta, follow **Okta: set up from start to finish** below. With Keycloak, gather the values in **Prerequisites** and continue at **Add to Your Overrides**.

### Okta: set up from start to finish

Use these steps when RPI is not yet connected to Okta. Every step is in the Okta Admin Console unless it names RPI. To add the RPI MCP Server to an RPI that already signs in with Okta, follow [RPI MCP Server](rpi-mcp-server.md), **Prepare sign-in**, **Okta**, instead.

#### 1. Create the RPI application

1. Go to **Applications** > **Applications** > **Create App Integration**.
2. Choose **OIDC - OpenID Connect**, then **Native Application**, for example named `rpi`.
3. Under **Grant type**, keep **Authorization Code** and tick **Refresh Token**.
4. Under **Client authentication**, choose **None** and keep **Require PKCE**. The RPI client holds no client secret.
5. Set **Sign-in redirect URIs** and **Sign-out redirect URIs** to your Interaction API address with a trailing slash, `https://<interactionapi-host>/`.
6. Save, and note the **Client ID**.

#### 2. Let your users sign in to the application

Either assign the people or groups who use RPI on the application's **Assignments** tab, or, when the application uses **Federation Broker Mode**, add a rule to its sign-on policy (**Sign On** tab, **User authentication**) that allows them. Federation Broker Mode ignores assignments.

#### 3. Configure the authorization server

Go to **Security** > **API** > **Authorization Servers** and open the server RPI will use, usually `default`.

1. Note its **Issuer URI**, for example `https://<okta-domain>/oauth2/default`, and its **Audience**, for example `api://default`.
2. On **Access Policies**, add a policy assigned to the `rpi` client. In it, add a rule with the grant types **Authorization Code** and **Refresh Token** (under **Advanced**), **Any user assigned the app** and **Any scopes**.
3. On **Claims**, add two claims so RPI can identify the user. Without them the access token carries the user only in `sub`, and RPI rejects it.

   | Name | Include in token type | Value | Include in |
   |---|---|---|---|
   | `email` | Access Token, Always | `user.email` | Any scope |
   | `preferred_username` | Access Token, Always | `user.login` | Any scope |

#### 4. Add the values to your overrides

Fill the `OpenIdProviders` block in **Add to Your Overrides** with:

| Value | From |
|---|---|
| `name` | `Okta` |
| `authorizationHost` | The authorization server's Issuer URI (step 3.1) |
| `clientID` | The application's Client ID (step 1.6) |
| `audience` | The authorization server's Audience (step 3.1) |
| `redirectURL` | `https://<interactionapi-host>/`, exactly as in step 1.5 |
| `customScopes` | Leave empty |

#### 5. Set up each person in RPI

RPI accepts an Okta sign-in only for a person set up as a user in RPI. Create each user in RPI with the same email address as their Okta login, and give them their tenants and groups.

#### 6. Test

Run `helm upgrade`, open the RPI client, choose **Okta** and sign in. To check what RPI offers, open `https://<integration-api-host>/api/v2/authentication/login-settings`: it lists an entry named `Okta` with `"authenticationType": "OpenID"`.

#### Troubleshooting

| Symptom | Fix |
|---|---|
| Okta shows "You are not allowed to access this app" | The user is not assigned to the application, or no sign-on policy rule allows them (step 2). The Okta **System Log** event for the attempt names the policy and rule |
| The System Log shows `no_matching_policy` for an `OAuth2 authorization request` | The authorization server has no access policy for the `rpi` client (step 3.2) |
| Okta shows a 400 about `redirect_uri` | The address the client sent is not in **Sign-in redirect URIs**. Okta compares it exactly, including the port and trailing slash |
| RPI says "Unauthorized" and its log reads "carries neither a username nor an email claim" | Add the claims to the access token (step 3.3) |
| RPI says "Unauthorized" and its log reads "does not match an RPI user" | Set the person up in RPI (step 5). If they did, the browser signed in with a different Okta account: sign out of Okta and sign in again |
| Signing out leaves a blank window | Add the Interaction API address to **Sign-out redirect URIs** (step 1.5) |

### Prerequisites

Before generating your overrides, set up your OIDC provider and gather the following values:

| Value | Where to find it |
|-------|-----------------|
| **Authorization Host** | Keycloak: the Keycloak base address without the realm, e.g. `https://<keycloak-host>/`. With Smart Activation: `https://<smartactivation-host>/auth/realms/redpoint-mercury`. Okta: the authorization server's Issuer URI, e.g. `https://<domain>/oauth2/default` |
| **Realm** | Keycloak only. The realm RPI signs in to |
| **Client ID** | The client ID RPI signs in with |
| **Audience** | Keycloak: the audience in the realm's access tokens. Okta: the authorization server's Audience, e.g. `api://default` |
| **Redirect URL** | Your RPI Interaction API URL, e.g. `https://rpi-interactionapi.example.com` |
| **Custom Scopes** | Okta only, usually none |

> **Important:** Complete your identity provider setup so you have the required values ready before configuring the chart.

### Add to Your Overrides

**New deployment:** Use the [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) **Generate** tab > **Step 8: Services** > **OpenID Connect** to include SSO in your initial overrides.

**Existing deployment:** Add the `OpenIdProviders` block to your overrides and run `helm upgrade`.

Okta:

```yaml
OpenIdProviders:
  enabled: true
  name: Okta
  authorizationHost: <issuer-uri>
  clientID: <client-id>
  audience: <audience>
  redirectURL: https://<interactionapi-host>/
```

Keycloak:

```yaml
OpenIdProviders:
  enabled: true
  name: keycloak
  authorizationHost: https://<keycloak-host>/
  realm: <realm>
  clientID: <client-id>
  audience: <audience>
  redirectURL: https://<interactionapi-host>/
```

`name` is compared exactly: `Okta` or `keycloak`.

With `smartActivation.enabled: true`, RPI signs in to the Smart Activation Keycloak: set `authorizationHost` to `https://<smartactivation-host>/auth/realms/redpoint-mercury` and `redirectURL`. `realm`, `clientID`, `audience` and the user lookup settings do not apply, and RPI always looks up that realm's users.

Without Smart Activation, to let RPI look up and list the realm's users, add `userLookup: true`. RPI then signs in to Keycloak as `userLookupClientID` (default `rpi-service`): a confidential client with a service account that can view users. Add its secret to the standard RPI Secret as `CDP_Keycloak_Client_Secret`, or with `secretsManagement.provider: sdk` to the vault as `RPI--UserManagement--Keycloak--ClientSecret` (`RPI__UserManagement__Keycloak__ClientSecret` on AWS).

Then apply:

```bash
helm upgrade redpoint-rpi ./chart -f overrides.yaml -n redpoint-rpi
```

### Users who also have an RPI user account

When the provider manages its own users (`supportsUserManagement: true`), set `matchNativeUsers: true` to let a user who also has an RPI user account work in RPI as that RPI user. The setting applies to the Interaction API and the Integration API, and is ignored when `supportsUserManagement` is `false`.

- A user is matched by user name, or by email address when the provider marks the email verified (`email_verified = true`). A user whose only link to an RPI user is an unverified email continues as the external user.
- A matched user works with that RPI user's tenants, groups and permissions. An `rpi-cluster-admin` role from the provider still makes them a cluster administrator.
- Users with no RPI user account continue to work as before.
- A user who matches more than one RPI user, or whose RPI user is not approved, is refused.

Before turning it on, check that each matching RPI user has the tenants and groups they need. A matched user no longer sees anything recorded under their identity provider identity: tenant memberships, groups, personal folder, alert registrations and followed files.

Set it through Helm values. RPI versions without this option ignore the setting.


</details>


---
<sub>Redpoint Interaction v7.9 | [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) | [Support](mailto:support@redpointglobal.com) | [redpointglobal.com](https://www.redpointglobal.com)</sub>
