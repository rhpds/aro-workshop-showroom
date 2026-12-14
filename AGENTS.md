# AGENTS.md — aro-workshop-showroom

Guidance for AI coding agents working in this repository. Humans can use it as an architecture map for local ARO HCP workshop development.

## What this repo is

**aro-workshop-showroom** combines:

1. **Workshop content** — Antora/AsciiDoc labs under `content/` (classic ARO themes: setup, ops, apps, Service Mesh, etc.).
2. **Local ARO HCP automation** — Ansible roles and a Makefile to provision/teardown an Azure Red Hat OpenShift **hosted control planes (HCP)** cluster on a laptop or CI, with Keycloak console auth and optional developer operators.

This is **not** the full RHPDS/AgnosticD deployment path. Catalog item `lb1803-aro-hcp-sandbox-azure` injects secrets (for example `ocp4_pull_secret`) on the bastion; here you use `automation/vars/local.yml` (gitignored).

Upstream reference for the cluster/Keycloak roles (clone for diffs):

```bash
git clone https://github.com/rhpds/aro-hcp-sandbox-workshop.git references/aro-hcp-sandbox-workshop
```

`references/` is gitignored.

## Repository layout

| Path | Purpose |
|------|---------|
| `Makefile` | `setup`, `cluster`, `destroy`, `workshop` (Antora build + local serve) |
| `automation/playbooks/aro-hcp.yml` | Single entry playbook: cluster → Keycloak → developer tools (provision) |
| `automation/vars/local.yml` | **Gitignored** — `guid`, Azure subscription, passwords, pull secret path |
| `automation/vars/local.yml.example` | Template for `local.yml` |
| `automation/ansible/roles/aro_hcp_cluster` | Azure RG, VNet, NSG, KV, MIs, RBAC, `az aro hcp cluster`, node pool |
| `automation/ansible/roles/aro_hcp_keycloak_auth` | Break-glass `oc`, Keycloak, `external-auth`, optional `additional-pull-secret` |
| `automation/ansible/roles/aro_hcp_developer_tools` | OLM: Web Terminal + Dev Spaces (`CheCluster`) |
| `content/` | Student-facing lab pages |
| `utilities/lab-build`, `lab-serve` | Build/serve static site to `./www` on port 8443 |
| `.venv/`, `.cache/` | Python venv and Ansible collections (gitignored) |

Deeper automation notes: `automation/ansible/README.md`.

## Naming and identity

- **`guid`** in `local.yml` (alphanumeric, short) drives almost all Azure names.
- Cluster: `aro<guid>` (e.g. `arohcp02`).
- Customer RG: `aro<guid>-aro-hcp-rg`.
- Managed RG: `aro<guid>-aro-hcp-managed-rg`.
- Key Vault: `kvaro<guid>` — **max 24 characters** for the full name (`kvaro` + `guid` ≤ 24); playbook asserts this.
- Kubeconfig after provision: `~/.kube/aro-hcp-aro<guid>.kubeconfig` (Keycloak role default).

Reusing the same `guid` after destroy/recreate gives a **new HCP DNS prefix** (`api.cluster.<new>.eastus2.aroapp-hcp.io`). The Keycloak role compares that URL to the existing kubeconfig and **deletes stale files**, then runs `az aro hcp cluster request-credential --admin --overwrite-existing`. Do not skip that step or rely on an old `~/.kube/aro-hcp-aro<guid>.kubeconfig` from a prior cluster.

Changing `guid` creates a **new** parallel cluster/RG; it does not replace a stuck delete of an old `guid`.

## Provision flow (`make cluster`)

1. **`aro_hcp_cluster`** — Matches [Microsoft’s ARO HCP quickstart](https://learn.microsoft.com/en-us/azure/openshift/quickstart-create-default-hosted-cluster?pivots=aro-hcp-az-cli): customer **NSG** on worker subnet, integration subnet **without** NSG, NSG-scoped RBAC, then `az aro hcp cluster create --nsg`. Waits until cluster `provisioningState` is **Succeeded**, then node pool (autoscale min/max).
2. **`aro_hcp_keycloak_auth`** — Admin kubeconfig, Keycloak in-cluster, `az aro hcp cluster external-auth create`. Console login: Keycloak user `admin` / `cluster_admin_password` from `local.yml`.
3. **`aro_hcp_developer_tools`** — Web Terminal and Dev Spaces subscriptions (requires Red Hat registry access).

Playbook loads `aro_hcp_pull_secret_file` into `ocp4_pull_secret` when set. That creates **`kube-system/additional-pull-secret`** (ARO HCP merges for operator pulls). **`az aro hcp cluster create` does not accept a pull secret**; do not try to add `--pull-secret` to cluster create.

### Required local configuration

Copy `automation/vars/local.yml.example` → `automation/vars/local.yml` and set at minimum:

- `guid`, `azure_subscription`
- `aro_hcp_use_current_az_login: true` for laptop `az login`, or SP fields for CI
- `cluster_admin_password`
- **`aro_hcp_pull_secret_file`** — path to Red Hat pull secret JSON (e.g. `~/Downloads/pull-secret.txt`) if installing operators from `registry.redhat.io`

Never commit `local.yml`, pull secrets, or kubeconfigs.

## Destroy flow (`make destroy`)

`roles/aro_hcp_cluster` → `remove_workload.yml` only:

1. `az aro hcp cluster delete --yes --no-wait`
2. Poll until cluster **NotFound** (up to ~60 minutes)
3. `az group delete` on customer RG `--no-wait`

Do **not** delete node pools or external-auth first (cluster delete handles them; deleting the last node pool is rejected).

HCP deletes can exceed Ansible’s wait window or fail with Azure `DeadlineExceeded` on the service-provider cluster; the RG may remain in **Deleting**. Agents should report Azure activity log messages rather than guessing.

If a new environment is needed while delete is stuck, pick a **new `guid`** and provision again.

## Workshop content (`make workshop`)

- `make build` — Antora site to `./www`
- `make serve` — Podman/Docker httpd on **8443**
- Labs under `content/modules/ROOT/pages/` assume a working cluster; setup labs may need URLs/kubeconfig aligned with your `guid` and HCP DNS.

## Long-running commands — tmux MCP (required when available)

Cursor agent **Shell** sessions often abort after short timeouts. A log file fed by an aborted shell is **not** proof a job is still running: the last line may be a task name like `Wait for Keycloak API readiness` while nothing is writing to the file.

Use the **user-tmux** MCP namespace for anything that can run more than a few minutes:

| Command | Suggested tmux session name |
|---------|----------------------------|
| `make cluster` | `aro-workshop-cluster` |
| `make destroy` | `aro-workshop-destroy` |
| Ad-hoc `ansible-playbook …` | Reuse `aro-workshop-cluster` or `aro-workshop-destroy` |
| Sync `az aro hcp cluster delete` / blocking `az group delete` | `aro-workshop-destroy` |

**Do not** use the Shell tool as the primary runner for these. **Do not** report status from `tail` / `grep` on `/tmp/*.log` alone when tmux is available — the pane is the source of truth.

### Start a run

1. **`list-sessions`** — see if `aro-workshop-cluster` (or destroy) already exists; reuse it when the pane is at a shell prompt from a finished run.
2. **`create-session`** with `name` (e.g. `aro-workshop-cluster`) only when no suitable session exists. Creating a session **without** **`execute-command`** leaves an idle pane; that is not a running provision.
3. Resolve the target pane (required for `execute-command` / `capture-pane`):
   - **`find-session`** `name` → `id` (e.g. `$21`)
   - **`list-windows`** `sessionId` → active window `id` (e.g. `@21`)
   - **`list-panes`** `windowId` → `paneId` (e.g. `%21`)
4. **`execute-command`** on that `paneId`, wrapping pipes in `sh -lc '…'`, for example:

   ```text
   sh -lc 'cd /path/to/aro-workshop-showroom && make cluster 2>&1 | tee /tmp/aro-workshop-cluster-$(date +%Y%m%d%H%M%S).log; echo EXIT:$?'
   ```

   Keep a timestamped log path for post-mortems; progress checks still use tmux, not `tail -f`.

5. Note the returned **`commandId`** for **`get-command-result`**.

### Poll while the job runs

Alternate these checks; do not assume silence means healthy progress.

| Tool | Use |
|------|-----|
| **`get-command-result`** `commandId` | `pending` = still running; `completed` + `exitCode` = finished. Prefer this for exit status. |
| **`capture-pane`** `paneId` + enough `lines` | Current Ansible task, Azure CLI output, `FAILED - RETRYING`, `PLAY RECAP`, shell prompt. Use when `get-command-result` stays `pending` or you need the latest task name. |

**Ansible markers in the pane (or log):**

- **Running:** new `TASK [...]` lines or `FAILED - RETRYING` (normal for uri/oc waits).
- **Succeeded:** `PLAY RECAP` with `failed=0`, then shell prompt and `EXIT:0` from the wrapper echo.
- **Failed:** `fatal:` / `PLAY RECAP` with `failed=1`, `make: *** [cluster] Error`, `EXIT:` non-zero.

If **`capture-pane`** shows a prompt and `PLAY RECAP` (or `TMUX_MCP_DONE_…` marker from tracked commands), the job is **done** — even if a log file stopped mid-task because a different shell was killed.

### Validate the job is actually running (not stuck)

1. **tmux:** `get-command-result` still `pending`, or **`capture-pane`** shows output newer than the last report (scrollback grows; retries print lines).
2. **Optional short Shell checks** (seconds, not the long runner): `pgrep -fl ansible-playbook` on the host — positive while Ansible is active; empty after finish. This supplements tmux; it does not replace it.
3. **Log file mtime:** `stat` on the tee path — if tmux says pending but the log has not grown for **>10 minutes** and the pane shows no retries, investigate (stuck task, VPN/DNS, Azure hang).

**Do not** tell the user “ansible stopped” based only on log line count or a static task header under `tail -f`.

### Validate cluster health (between polls or after failure)

Use quick commands (Shell is fine) with `guid` from `local.yml`:

```bash
# Provision still in Azure?
az aro hcp cluster show -g "aro${GUID}-aro-hcp-rg" -n "aro${GUID}" \
  --query properties.provisioningState -o tsv

# OpenShift API up? (kubeconfig from Keycloak role)
export KUBECONFIG="$HOME/.kube/aro-hcp-aro${GUID}.kubeconfig"
oc whoami
oc get deployment console -n openshift-console
curl -sk -o /dev/null -w '%{http_code}\n' \
  "https://keycloak-keycloak.apps.aro.cluster.<dns-prefix>.eastus2.aroapp-hcp.io/realms/master"
```

Cluster/API can be healthy while Ansible failed on a race (e.g. console deployment not created yet); **`make cluster`** is safe to re-run — cluster create is skipped when the cluster already exists.

### After completion

1. Read **`capture-pane`** for `PLAY RECAP` and errors.
2. Optionally read the tee log for full trace.
3. If `failed=1`, fix the role/playbook and **restart via `execute-command`** in the same session (do not rely on `--start-at-task` across dynamic `include_tasks` — it often does not match).

### When tmux MCP is unavailable

Ask the user to run `make cluster` or `make destroy` in their own terminal, watch `PLAY RECAP`, and paste failures. Do not claim success from a truncated agent Shell run.

## What agents should and should not do

**Do:**

- Keep Ansible changes aligned with the Microsoft quickstart (NSG + `--nsg` on create).
- Preserve destroy order (cluster, then RG).
- Use `guid`-based naming from defaults; avoid hardcoding `arohcp01`-style names in roles.
- Document new `local.yml` keys in `local.yml.example` and `automation/ansible/README.md`.
- Scope edits: workshop content vs automation are separate concerns unless the task spans both.

**Do not:**

- Run `make cluster` / `make destroy` only in the agent Shell tool when **user-tmux** is available; use tmux **`execute-command`** and poll **`capture-pane`** / **`get-command-result`** instead.
- Infer playbook progress from `/tmp/*.log` or `pgrep` alone while a tmux session may still hold the real run (or a finished `PLAY RECAP`).
- Commit `automation/vars/local.yml`, pull secrets, or SP passwords.
- Re-introduce “platform-only NSG” create paths that omit `--nsg` (ARM requires `networkSecurityGroupId`).
- Delete IAM/MIs/VNet before cluster delete in Ansible.
- Force-push or amend commits unless the user explicitly asks (see user git rules).
- Assume RHPDS catalog vars exist; map them to `local.yml` for local runs.

## Useful verification commands

```bash
# Azure
az aro hcp cluster show -g "aro${GUID}-aro-hcp-rg" -n "aro${GUID}" \
  --query properties.provisioningState -o tsv

# OpenShift (after Keycloak role)
export KUBECONFIG="$HOME/.kube/aro-hcp-aro${GUID}.kubeconfig"
oc whoami
oc get csv -n openshift-operators
oc get secret additional-pull-secret -n kube-system

# Failed HCP delete detail
az monitor activity-log list --resource-id "<cluster resource id>" --offset 24h \
  --query "[?contains(operationName.value,'delete')].properties.statusMessage" -o tsv
```

## RHPDS / production workshop

Production uses AgnosticV catalog `rh1-2027/lb1803-aro-hcp-sandbox-azure`, collection from `rhpds/aro-hcp-sandbox-workshop`, Showroom/Wetty on the bastion, and **`ocp4_pull_secret`** from `/includes/secrets/ocp4_token.yaml`. This repo’s **extra** `aro_hcp_developer_tools` role is for local `make cluster` only unless wired into catalog `infra_workloads`.

## Related docs

- `automation/ansible/README.md` — roles, versions, pull secret, networking
- [ARO HCP quickstart (Azure CLI)](https://learn.microsoft.com/en-us/azure/openshift/quickstart-create-default-hosted-cluster?pivots=aro-hcp-az-cli)