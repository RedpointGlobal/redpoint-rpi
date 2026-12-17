![redpoint_logo](../chart/images/redpoint.png)
# LuxSci

[< Back to Home](../README.md)

**LuxSci** sends RPI email through LuxSci and reports what happened to each message: delivery, opens, clicks, complaints and suppressions. It is off by default and runs in the RPI namespace. Only RPI calls it, so nothing is published through ingress.

A cloud administrator creates the resources it needs. A Kubernetes administrator then deploys it.

---

<details>
<summary><strong style="font-size:1.25em;">Prepare the resources (cloud administrators)</strong></summary>

### 1. PostgreSQL

Create a database and a user that owns it, once per environment. The installer creates the schema on every install and upgrade. If the pod's user does not own the database, the installer fails with `permission denied for database`.

With `kubernetes` or `csi` secrets the pod signs in with a password:

```sql
CREATE ROLE luxsci_app WITH LOGIN PASSWORD '<password>';
CREATE DATABASE luxsci OWNER luxsci_app;
```

With `sdk` secrets the pod signs in with its cloud identity. On Azure, connect as an Entra admin:

```sql
SELECT pgaadauth_create_principal_with_oid('<user-name>', '<identity-object-id>', 'service', false, false);
GRANT "<user-name>" TO CURRENT_USER;
CREATE DATABASE luxsci OWNER "<user-name>";
```

On AWS, create the user with `GRANT rds_iam`, and set `luxsci.rds.region` if the server is not in `us-east-1`. On Google Cloud SQL, create it with `gcloud sql users create <service-account-email> --type=cloud_iam_service_account`. Then create the database owned by it.

SQL Server is not supported. Back the database up: it is the only record of what was sent.

### 2. SFTP

LuxSci uploads its reports to an SFTP host on port 22. The host is required even if nobody drops batch files on it.

Create two users that start in the same folder:

| User | Access |
|---|---|
| Upload | Write new files into `incoming`. LuxSci is given this password, so grant nothing else |
| Access | Used by the service. Read and rename in `incoming`. Create and write `processed`, `parsing_failures`, `send_incoming`, `send_processed` and `send_failures` |

On Azure Blob Storage the host is `<account>.blob.core.windows.net` and a user name is `<account>.<container>.<local-user>`.

### 3. Messaging

The service owns an input and an output. RPI reads the output through five subscribers, one per event schema, filtered on the `event-schema` attribute.

| `event-schema` | Event Hubs consumer group | SQS queue | Pub/Sub subscription |
|---|---|---|---|
| `send_result_event` | `luxsci-output-send-result` | yours | `luxsci-output-send-result` |
| `delivery_event` | `luxsci-output-delivery` | yours | `luxsci-output-delivery` |
| `engagement_event` | `luxsci-output-engagement` | yours | `luxsci-output-engagement` |
| `disposition_event` | `luxsci-output-disposition` | yours | `luxsci-output-disposition` |
| `suppression_event` | `luxsci-output-suppression` | yours | `luxsci-output-suppression` |

- **Azure Event Hubs.** Hubs `luxsci-input` and `luxsci-output`. Consumer group `luxsci-input-send` on the input, and the five groups above on the output. Blob containers `luxsci-checkpoints` and `rpi-luxsci-checkpoints`, with soft delete and versioning off on their storage account.
- **AWS SQS and SNS.** An input queue and an output topic. Five RPI queues subscribed to the topic, each with raw message delivery on and a filter policy such as `{ "event-schema": ["delivery_event"] }`.
- **GCP Pub/Sub.** Topics `luxsci-input` and `luxsci-output`. Subscription `luxsci-input` on the input with a 300 second ack deadline, and the five subscriptions above on the output, each filtered such as `attributes.event-schema = "delivery_event"`.

Keep messages long enough to cover your longest outage. A send that expires on the broker is lost. Other names are fine: set them under `luxsci.eventHubs`, `luxsci.sqs` or `luxsci.pubsub`, and the RPI subscribers under `luxsci.luxsciPlugin`. See the [values reference](values_reference.yaml).

### 4. Identity

Set `cloudIdentity.enabled: true` and grant:

| Service | Needs |
|---|---|
| LuxSci | Send and receive on the input. Send on the output and read its properties. Read and write `luxsci-checkpoints` on Event Hubs. Read its secrets in the vault with `sdk` secrets |
| Execution Service | Send on the input. Receive on the five RPI subscribers. Read and write `rpi-luxsci-checkpoints` on Event Hubs |
| Queue Reader | Send on the input |

On AKS, add a federated credential for the `rpi-luxsci` service account. The installer uses the same one. A new credential takes a few minutes to work.

With `networkPolicy.enabled: true` and `networkPolicy.restrictRpiEgress: true`, outbound traffic is limited to ports 443, 1433, 5432, 27017 and the SMTP port. The chart then allows LuxSci to reach SFTP on port 22. Add any other port the transport uses, such as 5671 for Event Hubs, to `networkPolicy.additionalEgressPorts`.

Give the Kubernetes administrator the PostgreSQL details, the SFTP host, the identities and the messaging names.

</details>

<details>
<summary><strong style="font-size:1.25em;">Deploy the service (Kubernetes administrators)</strong></summary>

### 1. Enable the service

Add this to your overrides, then fill in the block for your transport: `eventHubs`, `sqs` or `pubsub`. On SQS, also set the five RPI queue URLs under `luxsciPlugin.sqs`.

```yaml
luxsci:
  enabled: true
  messaging:
    provider: <azureeventhubs | amazonsqs | googlepubsub>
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

- `username` is the LuxSci login a user sends as. `uid` is LuxSci's numeric ID for that login. Get both from your LuxSci account administrator. Never change a `uid` after go-live: everything already recorded stays under the old one.
- `reuseOperational` defaults to `true`, which creates the LuxSci database on the RPI operational server. That works only when the operational server is PostgreSQL and secrets are `kubernetes` or `csi`. With SQL Server or `sdk` secrets, set `reuseOperational: false` and give the PostgreSQL `host` and `username`, as above.
- When the LuxSci image tag differs from the RPI tag, set both images in full under `global.deployment.images.overrides`: `rpi-luxsci` and `rpi-luxsci-installer`.
- The schema installer runs in the pod before the service starts. Each upgrade stops the service before the new version starts. With `type: rollout`, an upgrade that changes the schema waits until the previous version is scaled to zero.

Report results are collected one report at a time per stream. `slotMinutes` is how many minutes each report covers and `cycleMinutes` is how often missing reports are requested. Change them under `reportIngest.streams.<stream>`. Changing `slotMinutes` requests the catch-up window again once. Shorter values use more of the LuxSci API rate limit, which sending shares.

| Stream | What it reports | `slotMinutes` | `cycleMinutes` |
|---|---|---|---|
| `delivery` | Sends, deliveries, deferrals, bounces and failures | 5 | 5 |
| `opens` | Opens | 5 | 5 |
| `clicks` | Clicks | 5 | 5 |
| `fbl` | Complaints | 30 | 15 |
| `suppression` | Suppressions | 60 | 30 |

### 2. Add the secrets

With `kubernetes` or `csi` secrets, add these keys to the standard RPI Secret. See [Secrets Management](secrets-management.md).

| Key | Value |
|---|---|
| `LuxSci_Integration_ApiToken` | The integration API token |
| `LuxSci_Integration_SecretKey` | The integration secret key |
| `LuxSci_User_<uid>_Password` | Each user's password, one key per `uid` |
| `LuxSci_Sftp_Upload_Password` | The upload user's password |
| `LuxSci_Sftp_Access_Password` | The access user's password |
| `LuxSci_Postgres_Password` | The PostgreSQL password, unless you reuse the operational server |

With `sdk` secrets, add these to the vault instead. Key Vault and Secret Manager names use `--`, Secrets Manager names use `__`. PostgreSQL needs no password.

| Vault secret | Value |
|---|---|
| `LuxSci--Integration--ApiToken` | The integration API token |
| `LuxSci--Integration--SecretKey` | The integration secret key |
| `LuxSci--Users--<n>--Password` | Each user's password. `<n>` is the user's position in `luxsci.users`, starting at 0 |
| `LuxSciSftp--Upload--Password` | The upload user's password |
| `LuxSciSftp--Access--Password` | The access user's password |

Reordering `luxsci.users` changes which secret each user reads, so rename the secrets when you reorder. Secrets are read when the pod starts: restart `rpi-luxsci` after adding or changing one, and after adding, removing or changing a user.

### 3. Check it

```bash
kubectl get pods -n <namespace> -l app.kubernetes.io/name=rpi-luxsci
kubectl port-forward -n <namespace> svc/rpi-luxsci 8080:80
```

In a second terminal:

```bash
curl -s http://localhost:8080/health/ready
```

The report names anything that is wrong. When it is healthy, RPI administrators can create a LuxSci Service channel and pick a user.

**Troubleshooting**

| Symptom | Fix |
|---|---|
| `helm upgrade` fails naming a value | Set the value named in the message |
| The pod runs but never becomes ready | Read `/health/ready`. It names the setting, secret or resource at fault |
| `... has no secret named LuxSci--...` | Add the named secret to the vault, then restart `rpi-luxsci` |
| `ClientAssertionCredential authentication failed` or `AADSTS700213` | Add a federated credential for `rpi-luxsci`. Wait a few minutes, then restart |
| `LuxSci configuration is not usable ... is missing` | Add the named key or secret |
| `The SFTP endpoint is not fully configured` | Add the SFTP passwords |
| The pod stays in `Init` after an upgrade | Read the installer log: `kubectl logs deploy/rpi-luxsci -c rpi-luxsci-installer -n <namespace>` |
| The installer refuses because sessions are still connected | Stop the previous version of `rpi-luxsci`. The pod retries on its own |
| `database "<name>" does not exist` | Create the database |
| `permission denied for database` | Make the pod's database user the owner of the database |
| `The messaging entity ... could not be found` | Create the hub, or fix its name in the values |
| LuxSci rejects valid credentials | The node clock is fast. LuxSci refuses requests dated ahead of its own clock |
| Batch sends work but queue-listener sends fail | The Queue Reader identity cannot send on the input |
| Reports never arrive | LuxSci cannot reach the SFTP host on port 22, or the upload user cannot write `incoming` |
| The log says a stream is `behind the 6 hour catch-up horizon` | Set `luxsci.reportIngest.catchUpHours` lower, for example `1`, so collection resumes at the current window. Results for the skipped windows never arrive |
| The log says a report `was almost certainly truncated and the rows past the cap are lost` | Lower `slotMinutes` for the stream it names under `luxsci.reportIngest.streams`. The rows already lost do not come back |

</details>
