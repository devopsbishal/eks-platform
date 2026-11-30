# eks

Wrapper around [`terraform-aws-modules/eks`](https://github.com/terraform-aws-modules/terraform-aws-eks)
(v21.30.2, commit `25c846a`). It encodes the decisions below; it is not a pass-through. The module
needs `aws >= 6.59`, plus the `tls` and `time` providers. Decided 2026-11-18/19.

## Kubernetes version and upgrade policy

**1.37, upgrade policy `STANDARD`.**

- 1.37 has been on EKS since 2026-10-01, and standard support ends 2027-12-01. The project ends long
  before that.
- Extended support is on by default. It doesn't prevent the automatic upgrade; it delays it by 12
  months and raises the control plane from $0.10/h to $0.60/h. At the end of extended support the
  control plane is upgraded anyway, at any time and with no notice.
- If someone forgets the date, `STANDARD` causes an unscheduled control-plane upgrade, and
  `EXTENDED` causes a bill six times higher, without anyone noticing. On a cost-capped cluster, the
  upgrade is the lesser failure. The wrapper hard-codes it.
- What actually protects an application is upgrading on schedule: check for deprecated APIs, then
  upgrade the control plane, the add-ons and the nodes. An automatic upgrade only touches the control
  plane.
- In production, `EXTENDED` is reasonable insurance for an upgrade that slips. It isn't an upgrade
  plan.

## Cluster access

**Authentication mode `API`. One access entry, the admin, given explicitly. Cluster creator admin
off.**

- In ConfigMap mode, anyone with RBAC write access to `kube-system/aws-auth` can map an IAM role to
  `system:masters`, which is a path from inside the cluster to cluster-admin. A typo in that
  ConfigMap locks out every user and node at once. In `API` mode, IAM controls who can change
  access, CloudTrail logs every change, and Terraform needs only the AWS provider.
- `API` is one-way: the ConfigMap method is disabled permanently.
- Managed node group roles need no entry. EKS creates those itself.
- **Admin:** `AmazonEKSClusterAdminPolicy`, cluster scope, for one principal ARN passed in by the
  caller from the gitignored `terraform.tfvars` (the ARN contains the account ID).
  - Today: an IAM user.
  - In the Identity Center account: the role ARN of `AWSReservedSSO_<PermissionSet>_<suffix>`,
    including its `/aws-reserved/sso.amazonaws.com/` path. Not the `sts` assumed-role ARN.
- **Why not `enable_cluster_creator_admin_permissions`:** it makes whoever runs `apply` the admin. If a
  different identity applies, your entry is replaced and `kubectl` returns `Unauthorized`.
- **CI has no entry.** GitHub Actions only pushes to ECR. Argo CD pulls from inside the cluster.
- **What breaks:**
  - A wrong ARN leaves nobody with access. `kubectl` returns `Unauthorized`, and the fix has to come
    from outside the cluster, through the EKS API.
  - An IAM principal deleted and recreated with the same ARN gets a new ID, so its entry stops
    working, with no error.
- **Known gap:** an IAM user means long-term access keys on the laptop. Moving to Identity Center
  removes them.

## API endpoint

**Private access on. Public access on, restricted to one `/32`.**

- Private access lets nodes reach the API server inside the VPC, so they keep working when the NAT's
  AZ fails (see the VPC README).
- Public access, limited to one `/32`, because there is no VPN, and a bastion means an instance, an
  IAM role, SSM access and a tunnel, about a session of work. IAM authentication is the real
  control; the CIDR list is a free second layer.
- The `/32` is a home IP, which is personal data, so it comes from the gitignored `terraform.tfvars`.
  The endpoint hostname is generated when the cluster is created and never appears in the repo.
- **What breaks:** the ISP changes the home IP, and `kubectl` **times out**. A timeout means the
  network blocked the request; `Unauthorized` means IAM or the access entry did. Fix: update the
  tfvars value and apply. An endpoint-access update takes several minutes.
- The scanners' "public endpoint" finding is suppressed, with this section as the reason.
- In production: private only, behind a VPN or SSM.

## Workload credentials

**EKS Pod Identity only. IRSA off (`enable_irsa = false`; the module default is `true`).**

- The cluster is recreated every session. An IRSA trust policy contains the cluster's OIDC issuer
  URL, which is different for every cluster, so every role's trust policy would change with every
  apply. A Pod Identity role trusts `pods.eks.amazonaws.com`, and the service-account-to-role mapping
  lives in an EKS association. The roles survive recreating the cluster and the move to another
  account.
- An unused OIDC provider is still a trust anchor. A role that trusts it with a loose `sub` condition
  can be assumed with any service account token in the cluster.
- Pod Identity doesn't stop a pod from taking the node role's credentials through instance metadata.
  The node group's IMDSv2 hop limit of 1 does (see Node group).
- Needs the `eks-pod-identity-agent` add-on, Linux EC2 nodes, and an AWS SDK version recent enough
  to support Pod Identity in the app.
- The GitHub Actions OIDC provider for CI is separate and not affected.

## Control-plane logs

**`audit` and `authenticator` only.** The module default also includes `api`.

| Type | Enabled | Why |
|---|---|---|
| `audit` | yes | who did what through the API: evidence for game days and the only record of who changed what |
| `authenticator` | yes | how an IAM principal mapped to a Kubernetes identity: debugs `Unauthorized` |
| `api` | no | noisy; mostly for debugging a server that AWS runs |
| `controllerManager`, `scheduler` | no | `kubectl get events` covers scheduling questions |

- Billed per GB ingested at the CloudWatch vended-logs rate. Measure it before destroying with the
  `IncomingBytes` metric (`AWS/Logs`, dimension `LogGroupName`, statistic `Sum`), then record it in
  COST.md. The log group's `storedBytes` lags: it read 0 after 40 minutes of a running cluster
  (2026-11-25), so it can't measure a cluster that lives one session.
- The module creates the log group (`/aws/eks/<name>/cluster`, 90-day retention), so
  `terraform destroy` deletes the logs too. They last one session. Pull out any evidence, such as a
  Logs Insights result, during the session.

## Add-ons

The module hard-codes `bootstrap_self_managed_addons = false`. Every core add-on has to be listed,
or nodes join and stay `NotReady`.

Versions are the newest for 1.37 from `aws eks describe-addon-versions`, looked up 2026-11-19, and
pinned (`most_recent = false`). Without the pin, a data source picks the newest version on every plan.

| Add-on | Version | Before nodes | Why |
|---|---|---|---|
| `vpc-cni` | `v1.23.3-eksbuild.1` | yes | `ENABLE_PREFIX_DELEGATION = "true"`. Nodes calculate max pods at launch: 110 with it, 35 without |
| `eks-pod-identity-agent` | `v1.5.0-eksbuild.3` | yes | running before the first workload asks for credentials |
| `kube-proxy` | `v1.37.0-eksbuild.39` | no | — |
| `coredns` | `v1.14.7-eksbuild.35` | no | a Deployment that needs nodes. Created first, it sits `DEGRADED` until the apply times out |

- **What breaks:** if prefix delegation arrives after the nodes, they stay at 35 pods until they're
  replaced.
- **Deferred to the Pod Identity stage (week 7):** give `vpc-cni` its own role through a Pod Identity
  association, and take `AmazonEKS_CNI_Policy` off the node role. Until then, the node role can
  create and attach ENIs anywhere in the VPC; the IMDS hop limit keeps pods from using it.
- Not installed: `aws-ebs-csi-driver` (nothing needs a PVC until the integration run) and
  `metrics-server`.

## Node group

One managed node group.

| Setting | Value | Module default | Why |
|---|---|---|---|
| AMI type | `AL2023_ARM_64_STANDARD` | `AL2023_x86_64_STANDARD` | `t4g` is arm64. The x86 default fails the node group at apply, after about 10 minutes of control-plane creation |
| Instance type | `t4g.large` | none | pod density and AZ availability, from the VPC README |
| Capacity | On-Demand | On-Demand | Spot saves cents on a 2-hour session and can interrupt a recorded demo. Spot belongs to the GPU stage |
| Min / desired / max | 2 / 2 / 3 | 1 / 1 / 3 | with one node, every AMI update or node replacement is a full outage. The PDB game day needs a second node to drain to |
| Subnets | the 3 private subnets | — | the Auto Scaling group spreads nodes across AZs |
| IMDS | IMDSv2 required, hop limit 1 | same | pods can't reach the node role's credentials |

- **`desired_size` is ignored after creation.** The upstream module sets
  `ignore_changes = [scaling_config[0].desired_size]` so that Terraform doesn't fight an autoscaler.
  Changing it later gives a plan with no changes. Resize through `min_size` or the CLI.
- T4g instances launch in **unlimited** CPU credit mode. Sustained CPU above the burstable baseline
  is billed as surplus credits. It matters for the kube-prometheus-stack integration run, not for an
  idle cluster.

## Secrets encryption

**The AWS-owned key: `encryption_config = null`.** In the module, that one input also turns off its
KMS key and the cluster role's encryption policy.

- Since March 2025, EKS envelope-encrypts all Kubernetes API data, not just Secrets, with an
  AWS-owned key at no cost, on 1.28 and later. The cluster is encrypted at rest either way.
- A customer-managed key adds a key policy, a CloudTrail record of every use, and the option to
  disable it and make every Secret unreadable. This cluster holds no real secrets, so those controls
  protect nothing here. The key would also cost $1/month prorated, and each session would leave one
  more key pending deletion for 30 days.
- The scanners' "secrets encryption not enabled" finding is suppressed. The rule assumes that no
  `encryption_config` means unencrypted, which hasn't been true since March 2025.
- In production with compliance requirements (PCI, customer-controlled keys): a customer-managed key.

## Service CIDR

**`172.20.0.0/16`, set explicitly**, because it can't be changed after the cluster is created.

- It's one of the two ranges EKS picks by default, so nothing about it is unusual. Setting it
  explicitly means the code says what the cluster uses, instead of EKS choosing at create time.
- It doesn't overlap the VPC (`10.20.0.0/16`), Docker's bridge (`172.17.0.0/16`), or the other
  ranges in the VPC README's CIDR plan.
- **What breaks if it overlaps something:** pods can't reach that network. kube-proxy captures
  traffic to service-CIDR addresses on the node, so a peered VPC, VPN or on-prem range inside
  `172.20.0.0/16` would be unreachable from pods, and the only fix is a new cluster.

## Network policy and node egress

**The VPC CNI network policy agent is on (`enableNetworkPolicy = "true"`)**, to practise
Kubernetes NetworkPolicy on EKS.

- It runs as an extra container in every `aws-node` pod and enforces NetworkPolicy objects with
  eBPF on each node. It costs a little CPU and memory per node, and nothing in AWS charges.
- Enabling it restricts nothing on its own. A pod that no policy selects keeps all its traffic, so
  until policies are written, every pod can reach anything.
- **Node security group egress stays open to everything** (upstream default; trivy `AWS-0104`,
  suppressed). With the VPC CNI, pods use the node's security group, so tightening it would
  tighten every pod at once: image pulls, STS, ECR and the EKS API would each need an allowlisted
  destination. Egress is meant to be restricted per workload with NetworkPolicy instead, which is
  only true once those policies exist.

## Cost per hour

| Item | $/h |
|---|---|
| EKS control plane, standard support | 0.10 |
| NAT gateway and its Elastic IP | 0.05 |
| 2 × `t4g.large` On-Demand ($0.0672 each, us-east-1) | 0.134 |
| **Total** | **about 0.28**, plus EBS, log ingestion and NAT data |
