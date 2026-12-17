![redpoint_logo](../chart/images/redpoint.png)
# Upgrading from v7.8 to v7.9

[< Back to Home](../README.md)

This guide covers upgrading an existing RPI v7.8 Helm deployment to v7.9. If you're deploying RPI for the first time, see the [Greenfield Installation](greenfield.md) guide instead.

> **Not ready to upgrade?** The v7.8 chart on the `main` branch remains available for critical fixes. You can stay on v7.8 as long as needed.

---

<details>
<summary><strong style="font-size:1.25em;">Helm Chart Changes</strong></summary>

Most v7.8 overrides work unchanged. **Breaking** changes need an edit before you upgrade. **Behavior** changes need no edit but work differently. **New** features are off until you turn them on, and new RPI settings use RPI's defaults. **Chart update** means the chart deploys or configures a component differently. [Chart Updates](#chart-updates) says what to check.

| Area | Change | Type |
|:---|:---|:---|
| Redpoint AI | `redpointAI.enabled`, `naturalLanguage`, `cognitiveSearch`, `modelStorage` and `logging` move under `redpointAI.model` and `redpointAI.nlp` | Breaking |
| Execution Service memory | If your overrides set `executionservice.resources.limits.memory` below 3Gi, the Execution Service accepts no work. The chart default is 3Gi, the minimum for production | Breaking |
| Execution Service concurrency | Each replica runs the smaller of `maxThreadsPerExecutionService` and its memory limit divided by 256Mi, so the default 3Gi runs 12 | Behavior |
| Execution Service shutdown | A stopping pod hands its running tasks to another replica instead of waiting for them. New `shutdown.drainSeconds` (default 0) and `shutdown.stopTimeoutSeconds` (default 400). The grace period default moves from 120 to 420 seconds | Behavior |
| Network policies | Inbound rules admit traffic between RPI services, Redis and RabbitMQ, which v7.8 blocked. Outbound policies still cover only Smart Activation | Behavior |
| Twilio Messaging | The schema installer runs when the service starts, not as a separate Job. The rollout preview Service is `rpi-twiliomessaging-preview` | Behavior |
| Callback API | Readiness, liveness and startup probes, on by default (`callbackapi.enableProbes`) | Behavior |
| Rebrandly with `sdk` | When `secretsManagement.provider` is `sdk`, Rebrandly reads `Rebrandly--ApiKey` from the vault | Behavior |
| Ingress controller | Chart-managed ingress-nginx moves from v1.14.3 to v1.15.1. ingress-nginx is retired upstream. To use another controller, see [Ingress](ingress.md) | Chart update |
| RPI sign-in with Keycloak | For `OpenIdProviders.name: keycloak` (your own Keycloak, not Smart Activation's), `authorizationHost` no longer includes `/realms/<realm>`. The realm moves to the new `OpenIdProviders.realm`, the configured `audience` is used, and user lookup needs `userLookup: true`. See [Chart Updates](#chart-updates) | Chart update |
| RPI MCP server | `redpointAI.mcp.enabled` deploys `rpi-mcpserver`, which lets AI clients use RPI as the signed-in user | New |
| LuxSci | `luxsci.enabled` deploys `rpi-luxsci`, which sends RPI email through LuxSci and reports delivery and engagement | New |
| Runtime tracing | `observability.telemetry.enabled` sends traces to an OpenTelemetry collector you run. If you don't run one, leave it off | New |
| Smart Activation cache image | `cdp-cache` has its own image override instead of sharing `rpi-redis` | New |
| Smart Activation | `integrationapi.enableOAuth` and `oauthClientId` sign in with an OAuth client. `initservice.sso_enabled` turns single sign-on on or off (default on) | New |
| Mail | `SMTPSettings.SMTP_TimeoutSeconds` (100), `SMTP_SendRetryWindowSeconds` (30), `SMTP_NotificationRetentionDays` (1) | New, RPI defaults |
| Realtime API decision history | `realtimeapi.DecisionHistoryProfileRecordLimit` (200) and `DecisionHistoryDaysInProfile` (365) | New, RPI defaults |
| MCP client sign-in | `interactionapi.mcpAuthorization.resources` and `redirectUris` for MCP clients that use RPI Authentication | New |
| Google Ads | `executionservice.plugins.googleAds.enabled` saves Customer Match files to the file output directory | New |
| Optional secrets | `secretsManagement.clusterEncryptionKey` and `rpiWebApiClientSecret` read `RPI_Cluster_Encryption_Key` and `RPI_WebApi_Client_Secret` | New |
| RPI outbound network policies | `networkPolicy.restrictRpiEgress: true` applies the outbound policies to every RPI service, including the plugins and the RPI MCP server, as well as Smart Activation. `networkPolicy.additionalEgressPorts` adds outbound ports | New |
| Settings RPI does not read | The chart no longer sends New Relic logging, the Realtime API's `RealtimeAPIKey`, the Callback API's queue `AllowedHosts`, the Deployment API's operational database `DatabaseSchema` or the Node Manager's `DisableHttpRedirect`. RPI 7.9 reads none of them. See Removed Settings | Behavior |

Cosmetic only: the chart version is 7.9.0, and the Helm Assistant guide is now [helm-mcp.md](helm-mcp.md).

### Breaking Changes

Fix every row that applies to you before upgrading.

<table style="width:100%;border-collapse:collapse;table-layout:fixed;line-height:1.4">
<colgroup><col style="width:31%"><col style="width:37%"><col style="width:20%"><col style="width:12%"></colgroup>
<thead>
<tr>
<th align="left">Setting</th>
<th align="left">Change</th>
<th align="left">Action</th>
<th align="left">If not done</th>
</tr>
</thead>
<tbody>
<tr>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere"><code>redpointAI:</code><br><code>&nbsp;&nbsp;enabled</code><br><code>&nbsp;&nbsp;naturalLanguage</code><br><code>&nbsp;&nbsp;cognitiveSearch</code><br><code>&nbsp;&nbsp;modelStorage</code><br><code>&nbsp;&nbsp;logging</code></td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">Moved to <code>redpointAI.model</code> and <code>redpointAI.nlp</code></td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">Rewrite the block using the mapping below</td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">The upgrade fails</td>
</tr>
<tr style="background:#fafbfc">
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere"><code>executionservice:</code><br><code>&nbsp;&nbsp;resources:</code><br><code>&nbsp;&nbsp;&nbsp;&nbsp;limits:</code><br><code>&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;memory</code></td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">Below 3Gi, the Execution Service accepts no work and raises an alert</td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">Set 3Gi or more. 3Gi is the default and the minimum for production</td>
<td style="padding:8px 12px;vertical-align:top;border-bottom:1px solid #eaecef;overflow-wrap:anywhere">No workflow runs</td>
</tr>
</table>

#### Redpoint AI mapping

| 7.8 | 7.9 |
|:---|:---|
| `redpointAI.enabled` | `redpointAI.nlp.enabled` |
| `redpointAI.naturalLanguage.ApiBase` | `redpointAI.model.ApiBase` |
| `redpointAI.naturalLanguage.ApiVersion` | `redpointAI.model.ApiVersion` |
| `redpointAI.naturalLanguage.ChatGptEngine` | `redpointAI.model.ChatGptEngine` |
| `redpointAI.naturalLanguage.ChatGptTemp` | `redpointAI.nlp.ChatGptTemp` |
| `redpointAI.cognitiveSearch.SearchEndpoint` | `redpointAI.nlp.cognitiveSearch.SearchEndpoint` |
| `redpointAI.modelStorage.*` | `redpointAI.nlp.modelStorage.*` |
| `redpointAI.logging.enableTrace` | `redpointAI.nlp.logging.enableTrace` |

Secret keys don't change.

### Behavior Changes

No edit needed. Check the ones that affect you.

| Area | What changes | What you can do |
|:---|:---|:---|
| Execution Service concurrency | Each replica runs the smaller of `maxThreadsPerExecutionService` and its memory limit divided by 256Mi, so the default 3Gi runs 12 | For more at once, add replicas, or raise `executionservice.jobExecution.maxThreadsPerExecutionService` and the memory limit together (256Mi per execution) |
| Execution Service shutdown | A stopping pod hands its running tasks to another replica instead of waiting for them. The grace period default moves from 120 to 420 seconds | Set `executionservice.shutdown.drainSeconds` to let tasks finish first. If you set your own grace period, keep it at least `drainSeconds` + `stopTimeoutSeconds` + 20, or lower `stopTimeoutSeconds` to fit. Otherwise Kubernetes stops the pod before the tasks are handed back, and the Node Manager reclaims them after about 10 minutes |
| Network policies | Inbound rules admit traffic between RPI services, Redis and RabbitMQ, which v7.8 blocked. Outbound policies still cover only Smart Activation | Nothing. To restrict RPI outbound traffic too, see [Restricting RPI outbound traffic](#restricting-rpi-outbound-traffic) |
| Twilio Messaging | The schema installer runs when the service starts. With `type: rollout`, the preview Service is `rpi-twiliomessaging-preview` | Nothing |
| Callback API | Readiness, liveness and startup probes | Set `callbackapi.enableProbes: false` to turn them off |
| Rebrandly with `sdk` | Reads `Rebrandly--ApiKey` from the vault (`Rebrandly__ApiKey` on AWS) | Add the key and give Rebrandly read access. Rebrandly isn't ready without it |

#### Restricting RPI outbound traffic

By default the outbound policies cover only Smart Activation, as in v7.8. To apply them to every RPI service too, including Rebrandly, Twilio Messaging, LuxSci and the RPI MCP server, set `restrictRpiEgress: true` and list every other port your services connect to outside the cluster:

```yaml
networkPolicy:
  enabled: true
  restrictRpiEgress: true
  additionalEgressPorts:
    - 5671    # Azure Service Bus or Event Hubs
    - 6380    # Azure Cache for Redis
    - 22      # SFTP
```

The ports are TCP, open to any address, and apply to every RPI and Smart Activation service.

### Chart Updates

Check the rows for the components you use.

| Area | What changes | What you do |
|:---|:---|:---|
| Ingress controller | Chart-managed ingress-nginx moves from v1.14.3 to v1.15.1 | Nothing. ingress-nginx is retired upstream. To use another controller, see [Ingress](ingress.md) |
| RPI sign-in with Keycloak | Applies to `OpenIdProviders.name: keycloak`, your own Keycloak for RPI sign-in, not the Keycloak Smart Activation deploys. `authorizationHost` is the Keycloak address without `/realms/<realm>`, and the realm goes in the new `OpenIdProviders.realm` (default `redpoint-mercury`). The chart sends your `audience` instead of `redpoint_dcc_internal`. User lookup in Keycloak is off unless `userLookup: true` | Move the realm from `authorizationHost` to `realm`, check `clientID` and `audience`, and set `userLookup: true` with `userLookupClientID` if you use lookup. See [Single Sign-On](single-sign-on.md) |

### Removed Settings

| Setting | If still in your overrides |
|:---|:---|
| `redpointAI.enabled`, `naturalLanguage`, `cognitiveSearch`, `modelStorage`, `logging` | Upgrade fails. See the Redpoint AI mapping |
| `keycloak.hostname`, `keycloak.realm_name` | Ignored |
| `interactionapi.productUpdateFeed` | Ignored |
| `executionservice.enableRPIAuthentication`, `nodemanager.enableRPIAuthentication` | Ignored |
| `executionservice.jobExecution.overrideCustomSQLReservedWords` | Ignored |
| `twiliomessaging.installer.backoffLimit`, `activeDeadlineSeconds` | Ignored |
| `realtimeapi.queueProvider.queueNames.recommendationsQueuePath` | Ignored |
| `logging.newRelic` under `executionservice`, `interactionapi`, `nodemanager` and `queuereader` | Ignored. RPI has no New Relic logger. The `NewRelic_ApiKey` Secret key is no longer read |
| Vault entry `RealtimeAPIConfiguration--AppSettings--RealtimeAPIKey` (`__` on AWS) | Ignored. RPI does not read it |
| `databases.operational.databaseSchema` | Ignored. RPI does not read it |

Remove ignored settings whenever convenient.

</details>

<details>
<summary><strong style="font-size:1.25em;">New Helm Chart Features</strong></summary>

All off by default.

### Redpoint AI

`redpointAI.model` holds the Azure OpenAI endpoint shared by the AI features. Natural language rule building moves to `redpointAI.nlp` and works as before. The MCP tool server is new: it lets AI clients such as Claude or VS Code use RPI, signed in as the user. It doesn't need `redpointAI.model`.

```yaml
redpointAI:
  model:
    ApiBase: https://<your-openai-name>.openai.azure.com/
    ApiVersion: <azure-openai-api-version>
    ChatGptEngine: <chat-model-deployment-name>
  nlp:
    enabled: true
  mcp:
    enabled: true
    defaultClientId: <your-rpi-tenant-guid>
```

Natural language rule building still needs the Secret key `RPI_NLP_API_KEY`. To set up the MCP tool server, see [RPI MCP Server](rpi-mcp-server.md).

### LuxSci

Sends RPI email through LuxSci and reports delivery and engagement. It needs PostgreSQL, an SFTP host and a message transport.

```yaml
luxsci:
  enabled: true
  messaging:
    provider: azureeventhubs      # or amazonsqs, or googlepubsub
  integration:
    host: <luxsci-api-host>
  users:
    - username: <luxsci-login>
      uid: "<luxsci-uid>"
  sftp:
    host: <sftp-host>
    uploadUsername: <upload-user>
    accessUsername: <access-user>
  postgres:
    reuseOperational: false
    host: <postgres-host>
    username: <postgres-user>
```

See [LuxSci](luxsci.md).

### Runtime tracing

Sends traces and request metrics from the RPI services to an OpenTelemetry collector. It's for teams that already run a collector. RPI doesn't need it.

```yaml
observability:
  telemetry:
    enabled: true
    endpoint: http://<collector-host>:4318
```

10% of traces are kept by default (`samplingRatio`). Logs are sent only for the services in `logs.services`. Changing these settings restarts the services.

### Smart Activation cache image

The Smart Activation cache has its own image override, `cdp-cache`. In v7.8 it shared the `rpi-redis` override.

```yaml
global:
  deployment:
    images:
      overrides:
        cdp-cache: myregistry.example.com/cdp/cache:1.2.3
```

### Other new settings

| Setting | Purpose |
|:---|:---|
| `SMTPSettings.SMTP_TimeoutSeconds`, `SMTP_SendRetryWindowSeconds`, `SMTP_NotificationRetentionDays` | Mail timeout, retry window and notification retention |
| `realtimeapi.DecisionHistoryProfileRecordLimit`, `DecisionHistoryDaysInProfile` | Decision history kept per visitor profile |
| `interactionapi.mcpAuthorization.resources`, `redirectUris` | MCP clients that sign in with RPI Authentication |
| `executionservice.plugins.googleAds.enabled` | Saves Google Ads Customer Match files to the file output directory |
| `secretsManagement.clusterEncryptionKey` | Cluster encryption key, from `RPI_Cluster_Encryption_Key` |
| `secretsManagement.rpiWebApiClientSecret` | `rpiwebapi` client secret, from `RPI_WebApi_Client_Secret` |
| `networkPolicy.additionalEgressPorts` | Extra outbound ports |
| `integrationapi.enableOAuth`, `oauthClientId` | Smart Activation signs in to the Integration API with an OAuth client |
| `initservice.sso_enabled` | Smart Activation single sign-on (default `true`) |

See [Secrets Management](secrets-management.md) for the Secret keys.

</details>

<details>
<summary><strong style="font-size:1.25em;">Upgrade Checklist</strong></summary>

1. Fix the Breaking Changes that apply to you.
2. Review the Behavior Changes, especially Execution Service concurrency.
3. If your overrides set `global.deployment.images.tag`, change it to the 7.9 build.
4. Run your usual `helm upgrade` with your overrides file.
5. Remove any ignored settings.

</details>

---

## Next Steps

Use the [Helm Assistant Web UI](https://rpi-helm-assistant.redpointcdp.com) **Reference** and **Chat** tabs to browse configuration and ask questions.

---
<sub>Redpoint Interaction v7.9 | [Helm Assistant](https://rpi-helm-assistant.redpointcdp.com) | [Support](mailto:support@redpointglobal.com) | [redpointglobal.com](https://www.redpointglobal.com)</sub>
