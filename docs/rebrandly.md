![redpoint_logo](../chart/images/redpoint.png)
# Rebrandly

[< Back to Home](../README.md)

**Rebrandly** shortens the links in RPI messages through Rebrandly. It is off by default and runs in the RPI namespace. Only RPI calls it, so nothing is published through ingress.

A Kubernetes administrator deploys it.

---

<details>
<summary><strong style="font-size:1.25em;">Deploy the service (Kubernetes administrators)</strong></summary>

### 1. Have these ready

| Item | Notes |
|---|---|
| Rebrandly account | The API key |
| Redis | The chart's own Redis, the default, or yours |
| Identity | With `sdk` secrets: `cloudIdentity.enabled: true`, read access to the API key in the vault, and on AKS a federated credential for the `rpi-rebrandly` service account. A new credential takes a few minutes to work |

### 2. Enable the service

Add this to your overrides.

```yaml
rebrandly:
  enabled: true
```

To use your own Redis instead of the chart's:

```yaml
rebrandly:
  enabled: true
  redisSettings:
    type: external
    hostname: <redis-host>
    port: 6379
```

On Azure, set `redisSettings.useAzureCredentials: true` to sign in to your Redis with the pod's identity instead of a password.

The Execution Service, the Interaction API and the Queue Reader reach the service automatically.

### 3. Add the secrets

With `kubernetes` or `csi` secrets, add these keys to the standard RPI Secret. See [Secrets Management](secrets-management.md).

| Key | Value |
|---|---|
| `Rebrandly_ApiKey` | The Rebrandly API key |
| `Rebrandly_Redis_Password` | The Redis password, when you use your own Redis without `useAzureCredentials` |

With `sdk` secrets, add the API key to the vault instead:

| Vault secret | Value |
|---|---|
| `Rebrandly--ApiKey` | The Rebrandly API key. On AWS Secrets Manager, `Rebrandly__ApiKey` |

Under `sdk`, the Redis password is not read from the vault. Use the chart's own Redis, or on Azure your own Redis with `useAzureCredentials: true`.

The key is read when the pod starts. Restart `rpi-rebrandly` after changing it.

### 4. Check it

```bash
kubectl get pods -n <namespace> -l app.kubernetes.io/name=rpi-rebrandly
kubectl port-forward -n <namespace> svc/rpi-rebrandly 8080:80
```

In a second terminal:

```bash
curl -s http://localhost:8080/health/ready
```

The report names anything that is wrong.

**Troubleshooting**

| Symptom | Fix |
|---|---|
| `helm upgrade` fails naming a value | Set the value named in the message |
| With `sdk` secrets the pod exits with `The ApiKey field is required` | The image is too old to read the vault. Use a current Rebrandly image |
| `Rebrandly:ApiKey could not be read from Rebrandly--ApiKey` | Add the secret to the vault, or let the identity read it. Then restart `rpi-rebrandly` |
| `ClientAssertionCredential authentication failed` or `AADSTS700213` | Add a federated credential for `rpi-rebrandly`. Wait a few minutes, then restart |
| The pod is not ready and names Redis | Check `redisSettings` and the Redis password |

</details>
