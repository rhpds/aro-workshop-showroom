# aro_workshop.automation

Ansible collection for standing up an ARO HCP cluster from this workshop repo.

`roles/aro_hcp_cluster` and `roles/aro_hcp_keycloak_auth` are copied from
[rhpds/aro-hcp-sandbox-workshop](https://github.com/rhpds/aro-hcp-sandbox-workshop).
Keep a local copy for diffs:

```bash
git clone https://github.com/rhpds/aro-hcp-sandbox-workshop.git references/aro-hcp-sandbox-workshop
```

(`references/` is gitignored.)
The cluster role creates or deletes the ARO HCP cluster. The Keycloak role
deploys Keycloak on the cluster, registers `az aro hcp cluster external-auth`,
and wires the OpenShift console to that IdP (not Azure AD).
`aro_hcp_developer_tools` installs the Web Terminal and Dev Spaces operators
(OLM subscriptions plus a `CheCluster`); student labs that teach operator
install (for example Sandboxed Containers) are unchanged.

Fully qualified names, once this collection is installed:
`aro_workshop.automation.aro_hcp_cluster`,
`aro_workshop.automation.aro_hcp_keycloak_auth`, and
`aro_workshop.automation.aro_hcp_developer_tools`.

## Run locally

Requires Azure CLI (`az`), Podman or Docker (for the lab site), and `curl`.
Ansible and `kubernetes.core` install via the repo Makefile.

```bash
cp automation/vars/local.yml.example automation/vars/local.yml
# fill in the service principal and cluster_admin_password

make setup
make cluster          # provision
make destroy          # teardown
make workshop         # build + serve lab guide at http://localhost:8443/
```

`local.yml` is gitignored. The playbook defaults the control plane and the node
pool to 5.0. Set `aro_hcp_cluster_version` or `aro_hcp_cluster_np_version` in
`local.yml` to override either one.

The node pool is created with autoscaling, minimum 2 and maximum 4, and the
cluster autoscaler is capped at 4 nodes. A fixed `--replicas` count is not set.

Control plane version is `5.0` (channel id). Node pool version must be full
`x.y.z` (default `5.0.4`). Set `aro_hcp_use_current_az_login: true` in
`local.yml` to use your existing `az login` instead of a service principal.

On provision, `aro_hcp_keycloak_auth` then `aro_hcp_developer_tools` run after
the cluster role. Console login is Keycloak user `admin` with
`cluster_admin_password` from `local.yml`, not kubeadmin. Dev Spaces uses the
same IdP. Disable either operator with
`aro_hcp_developer_tools_install_web_terminal: false` or
`aro_hcp_developer_tools_install_devspaces: false` in `local.yml`. For RHPDS
on the bastion, set `aro_hcp_keycloak_kubeconfig_dir: /home/azure/.kube` in
catalog vars if needed.

Keep `guid` short. The role names the Key Vault `kvaro<guid>`, and Azure Key
Vault names are limited to 24 characters.

Set `aro_hcp_pull_secret_file` in `local.yml` to a Red Hat pull secret JSON file
(download from console.redhat.com). The playbook creates `kube-system/additional-pull-secret`
(Keycloak pre-workload); `az aro hcp cluster create` has no pull-secret flag.

Networking follows the [ARO HCP quickstart](https://learn.microsoft.com/en-us/azure/openshift/quickstart-create-default-hosted-cluster?pivots=aro-hcp-az-cli):
customer NSG on the worker subnet, integration subnet without NSG, NSG-scoped
RBAC before `az aro hcp cluster create --nsg`.

The role also adds inbound **TCP 80/443 from Internet** on that NSG. The default
ingress router `Service` uses `externalTrafficPolicy: Local`, so route traffic
hits worker NICs with the client source IP; an empty BYO NSG blocks console and
apps routes while the API (separate front door) still works.
