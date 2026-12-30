<h1 align="center">
  <img src="assets/icon.png" alt="" width="80" height="80">
  <br>
  selectel-llmd
</h1>

A temporary Selectel Managed Kubernetes cluster for llm-d experiments. One Terraform root manages the project, private network, SNAT router, basic control plane, Cilium, two GPU workers and Argo CD. The Kubernetes API is public. Selectel MKS manages Cilium. Helm installs Argo CD and its NetworkPolicies, enforced by Cilium. OpenStack Octavia exposes Argo CD over HTTPS. No models or inference services are installed.

## Before you start

**The cluster keeps billing until you destroy it.** Check [prices](https://selectel.ru/services/cloud/servers/gpu/), [MKS charges](https://docs.selectel.ru/managed-kubernetes/about/payment/), quotas and capacity in ru-7a. Each worker uses [flavor 13960](https://docs.selectel.ru/cloud-servers/create/configurations/) with one NVIDIA L4 (24 GB), 8 vCPUs, 32 GiB RAM and a separate 64 GB fast SSD. The two GPUs have separate memory. Looking up the flavor does not reserve capacity.

At 69.52 RUB per worker-hour, five hours cost 695.20 RUB for compute alone. Allow for disks, networking, the separately billed load balancer and floating IP, cluster services and teardown. With 1,000 RUB, set a reminder before starting. There is no automatic shutdown or spending cap.

## Network and SSH

Octavia listens on TCP 443 and passes TLS through to NodePort 30443 on both private workers. The [listener ACL](https://docs.selectel.ru/cloud-servers/load-balancers/rules-and-policies/create-rule-tcp-udp/) allows one IPv4 /32. It covers the public load balancer only. Internal clients can still reach NodePorts directly. The Kubernetes API remains public and uses client certificates.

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

Use the existing HomeLab bucket. On a fresh checkout, copy `yc.s3.tfbackend.example` to `yc.s3.tfbackend` inside `terraform/` and fill in only the bucket name. The object key is `selectel-llmd.tfstate`. Restrict access to state and saved plans because they contain Kubernetes client credentials. Run only one Terraform operation at a time.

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
terraform output -raw argocd_url
terraform plan
```

Check that the Octavia listener allows only the configured /32. Verify HTTPS from the allowed address and confirm a connection from another network fails. Argo CD starts with a self-signed certificate. Verify the certificate before sending credentials or use the tunnel below. After a worker replacement, run Terraform again to refresh the pool member IPs.

On each worker, verify `sudo sshd -T | grep -E '^(authenticationmethods|passwordauthentication|kbdinteractiveauthentication) '` reports `publickey`, `no` and `no` respectively.

Get the initial password for the admin user in a private terminal and open [Argo CD](https://localhost:8080) through the tunnel.

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
echo
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

## Tear down

Stop the tunnel. Keep the Kubernetes API accessible while Terraform removes Argo CD. This destroys the entire dedicated project. Check the Selectel console for remaining charges.

```bash
terraform destroy
terraform state list
rm -f ./kubeconfig
unset KUBECONFIG
```

## Offline checks

With the providers installed, run `terraform fmt -check -recursive` and `terraform test`. The tests use mock providers. For validation without credentials run `OS_DOMAIN_NAME=123456 OS_USERNAME=mock OS_PASSWORD=mock terraform validate`.
