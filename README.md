<h1 align="center">
  <img src="assets/icon.png" alt="" width="80" height="80">
  <br>
  selectel-llmd
</h1>

A temporary Selectel Managed Kubernetes cluster for llm-d experiments. Terraform creates the project, private network, SNAT router, basic control plane, two GPU workers and Octavia. Selectel manages Cilium. No models or inference services are installed.

## GitOps

Terraform installs Argo CD with Helm. The Argo CD Terraform provider creates `argocd_application.root` through a temporary Kubernetes port forward using the MKS client certificate. The `root` Application watches `argocd/root/` on the public repository's `main` branch. Publish the manifests and charts there before applying Terraform. Changes to this branch can grant cluster-wide privileges.

The root syncs the `infra` AppProject, then the `infra` ApplicationSet. Both generated Applications share the project and deploy separate Helm charts with pinned upstream dependencies. Argo CD creates namespaces, syncs changes, self-heals and prunes removed resources.

| Application | Chart | Destination |
| --- | --- | --- |
| envoy | Envoy Gateway and Gateway API resources | envoy-gateway-system, llmd |
| monitoring | VictoriaMetrics K8s Stack and Grafana | monitoring |

Terraform creates the `llmd` namespace and its `gateway-tls` Secret with a self-signed certificate for the floating IP before syncing the root application. Envoy terminates TLS and accepts HTTPRoutes from `llmd` only. No routes are attached yet. Argo CD and Grafana use ClusterIP and local port forwarding.

The provider reads the password from `argocd-initial-admin-secret` on each run. Changing the admin password or deleting that Secret requires updating provider authentication first, including for teardown. The port forward uses the authenticated MKS connection. Certificate verification is disabled only for the self-signed Argo CD endpoint inside the tunnel.

## Before you start

**The cluster keeps billing until you destroy it.** Check [prices](https://selectel.ru/services/cloud/servers/gpu/), [MKS charges](https://docs.selectel.ru/managed-kubernetes/about/payment/), quotas and capacity in ru-7a. Each worker uses [flavor 13960](https://docs.selectel.ru/cloud-servers/create/configurations/) with one NVIDIA L4 (24 GB), 8 vCPUs, 32 GiB RAM and a separate 64 GB fast SSD. The two GPUs have separate memory. Looking up the flavor does not reserve capacity.

At 69.52 RUB per worker-hour, five hours cost 695.20 RUB for compute alone. Allow for disks, networking, the separately billed load balancer and floating IP, cluster services and teardown. With 1,000 RUB, set a reminder before starting. There is no automatic shutdown or spending cap.

## Network and SSH

Octavia listens on TCP 443 and passes TLS through to Envoy on NodePort 31443 on both private workers. The listener allows one IPv4 /32. The Envoy NodePort remains reachable from the private network. Keep the port in `argocd/infra/envoy/values.yaml` in sync with the deployed Octavia pool by running Terraform after any port change. The Kubernetes API remains public and uses client certificates.

Save your trusted public IPv4 address in `terraform/admin.ipv4` (one address, no prefix). For example, from the repository root on the client machine, if the browser connects directly:

```bash
curl -4 --noproxy '*' -fsS https://api.ipify.org > terraform/admin.ipv4
```

Check the address before applying. A VPN, proxy or shared NAT can change who has access. When the address changes, update the file and run Terraform again. The file is ignored by Git. The ACL is stored in Terraform state.

Terraform registers `~/.ssh/id_rsa.pub` with Selectel. Set the path in `kubernetes.tf` to your own OpenSSH public key if needed. Keep the private key local. Workers have private IPs and cloud-init configures SSH for public keys only. Access requires a route to the subnet. The service account password below authenticates Terraform to Selectel. Argo CD has its own login.

## Deploy

Use Terraform 1.10+ and kubectl. Start a clean shell without a preselected OpenStack project. Use a Selectel service account with account-level access to create and delete projects and manage their networks and MKS clusters. Load secrets from your password manager into the shell.

| Environment variable | Value |
| --- | --- |
| OS_DOMAIN_NAME | Selectel account number |
| OS_USERNAME | Service user name |
| OS_PASSWORD | Service user password |
| AWS_ACCESS_KEY_ID | Yandex Object Storage access key |
| AWS_SECRET_ACCESS_KEY | Yandex Object Storage secret key |

Use the existing HomeLab bucket. On a fresh checkout, copy `yc.s3.tfbackend.example` to `yc.s3.tfbackend` inside `terraform/` and fill in only the bucket name. The object key is `selectel-llmd.tfstate`. Restrict access to state and saved plans. They contain Kubernetes client credentials, the Argo CD initial admin password and the gateway TLS private key. Run only one Terraform operation at a time.

```bash
cd terraform
terraform init -backend-config=yc.s3.tfbackend
terraform validate
terraform plan
terraform apply
```

On first apply the flavor lookup runs after project creation. If provisioning fails, inspect the project immediately and destroy any resources you do not intend to keep.

## Verify

Run from the same directory. Check for two Ready workers with one allocatable GPU each, healthy Argo CD pods and a clean second plan.

```bash
export KUBECONFIG="$PWD/kubeconfig"
(umask 077 && terraform output -raw kubeconfig > "$KUBECONFIG")
kubectl get nodes
kubectl get nodes -o 'custom-columns=NODE:.metadata.name,GPU:.status.allocatable.nvidia\.com/gpu'
kubectl -n argocd get pods
kubectl -n argocd get svc argocd-server -o wide
kubectl -n argocd get applications,applicationsets,appprojects
kubectl -n llmd get gateway llmd
kubectl -n envoy-gateway-system get svc
kubectl -n monitoring get pods
terraform output -raw gateway_url
terraform plan
```

Check the listener ACL from both an allowed and a blocked address. Wait for both generated Applications to be Synced and Healthy. Check that the Envoy Service uses NodePort 31443. Expect HTTP 404 until an HTTPRoute is attached. After a worker replacement, run Terraform again to refresh the pool member IPs.

```bash
kubectl -n llmd get secret gateway-tls -o jsonpath='{.data.tls\.crt}' | base64 -d > gateway.pem
curl --cacert gateway.pem -i "$(terraform output -raw gateway_url)"
```

On each worker, verify `sudo sshd -T | grep -E '^(authenticationmethods|passwordauthentication|kbdinteractiveauthentication) '` reports `publickey`, `no` and `no` respectively.

Get the initial password for the admin user in a private terminal and open [Argo CD](https://localhost:8080) through the tunnel.

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
echo
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

## Monitoring

The stack includes VMAgent, VMSingle, VMAlert, Alertmanager, node exporter, kube-state-metrics and Grafana. VMAgent scrapes every 60 seconds. VMSingle keeps up to one day of metrics on ephemeral storage. Replacing the pod discards its data. Run these commands in a separate terminal with the same kubeconfig and open [Grafana](http://localhost:3000) as `admin`.

```bash
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d
echo
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

## Tear down

Stop both tunnels. Keep Argo CD running while the root Application cascades deletion to its children during Terraform teardown. This destroys the entire dedicated project. Check the Selectel console for remaining charges.

```bash
terraform destroy
terraform state list
rm -f ./kubeconfig
unset KUBECONFIG
```

## Offline checks

With the providers installed, run `terraform fmt -check -recursive` and `terraform test`. The tests use mock providers. For validation without credentials run `OS_DOMAIN_NAME=123456 OS_USERNAME=mock OS_PASSWORD=mock terraform validate`.


To reproduce Argo CD rendering from the repository root, build dependencies and explicitly pass each values file. The monitoring override removes the upstream default 20 GiB PVC.

```bash
for app in envoy monitoring; do
  helm dependency build "argocd/infra/$app"
  helm lint "argocd/infra/$app" -f "argocd/infra/$app/values.yaml"
done
helm template envoy argocd/infra/envoy -n envoy-gateway-system -f argocd/infra/envoy/values.yaml --include-crds > /dev/null
helm template monitoring argocd/infra/monitoring -n monitoring -f argocd/infra/monitoring/values.yaml --include-crds > /dev/null
```
