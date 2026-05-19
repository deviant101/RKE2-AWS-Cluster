# Issue # 01

## Scenario
When i fetched the kubeconfig to my local machine for kubectl i was getting issue with connecting to kube api server

## Error

```
Unable to connect to the server: dial tcp [IP_ADDRESS]:6443: connect: connection refused
```

## Root Cause

The problem is clear — the TLS cert was generated without the public IP 44.212.49.34 in the SAN list because tls_san was set to ""

## Solution

Add the public ip in the tls sans list of the config file

## Fix

Now I'll fix the script to auto-discover the public IP from EC2 metadata and always add it to tls-san, plus include the tls_san variable if provided:

the control plane script should automatically discover and add the instance's own public IP via the EC2 metadata service, so you never need to know the IP beforehand.


# Issue # 02

## Scenario

Some pods from the running helm chart were not being scheduled on the nodes and were showing pending status

## Error

```
Events:
  Type     Reason            Age   From               Message
  ----     ------            ----  ----               ------
  Warning  FailedScheduling  10m   default-scheduler  0/3 nodes are available: 3 node(s) had taint {node.cloudprovider.kubernetes.io/uninitialized: true}, that the pod didn't tolerate.
``` 

## Root Cause

When cloud-provider-name: external is set, kubelet automatically adds this taint to all nodes:

```
node.cloudprovider.kubernetes.io/uninitialized=true:NoSchedule
```

## Solution

Remove the taint manually by running the following command:

```
kubectl taint nodes --all node.cloudprovider.kubernetes.io/uninitialized-
```

**OR**

Add the aws ccm installation configuration in the script


# Issue # 03

## Scenario

AWS Cloud Controller Manager Helm install completed, but 0 CCM pods were deployed.

## Error

```
NAMESPACE     NAME                                           DESIRED   CURRENT   READY   UP-TO-DATE   AVAILABLE   NODE SELECTOR                            AGE
kube-system   daemonset.apps/aws-cloud-controller-manager    0         0         0       0            0           node-role.kubernetes.io/control-plane=   7m11s
```

## Root Cause

The chart install succeeded, but the DaemonSet selector did not match control-plane nodes in this cluster:

- DaemonSet expected: `node-role.kubernetes.io/control-plane=""`
- RKE2 node label was: `node-role.kubernetes.io/control-plane=true`

After fixing selector, 2 additional blockers were found:

- image tag `v1.34.1` was not available in `registry.k8s.io/provider-aws/cloud-controller-manager`
- `--use-service-account-credentials=true` caused CrashLoop (`serviceaccounts "aws-cloud-provider" is forbidden`)

## Solution

Override chart values in the control plane manifest AddOn:

- set `nodeSelector.node-role.kubernetes.io/control-plane: "true"`
- use a valid image tag (`v1.34.0`)
- remove `--use-service-account-credentials=true`

## Fix

Updated `control-plane-init.sh` HelmChartConfig generation so new clusters deploy CCM with working selector, args, and image tag.


# Issue # 04

## Scenario

AWS CCM was running, but nodes still had empty providerID and CCM logs showed instance lookup failures.

## Error

```
kubectl get nodes -o custom-columns=NAME:.metadata.name,PROVIDERID:.spec.providerID
NAME              PROVIDERID
ip-172-31-0-114   <none>
ip-172-31-1-149   <none>
ip-172-31-2-33    <none>

E.... node_controller.go:285] Error getting instance metadata for node addresses: instance not found
```

## Root Cause

With external cloud provider mode, kubelet did not set `node.spec.providerID`.

AWS CCM can map nodes more reliably when providerID is present (expected format includes AWS scheme and instance id, for example `aws:///us-east-1a/i-xxxxxxxxxxxxxxxxx`).

## Solution

Set kubelet `provider-id` during node bootstrap on both control plane and worker nodes using IMDS metadata:

- `instance-id`
- `placement/availability-zone`

Then set:

```
provider-id=aws:///<availability-zone>/<instance-id>
```

## Fix

Updated both `control-plane-init.sh` and `worker-init.sh` to:

1. fetch IMDSv2 token
2. read instance-id and availability-zone
3. set kubelet arg `provider-id=aws:///$AZ/$INSTANCE_ID`


# Issue # 05

## Scenario

After destroy/reapply, nodes had providerID but system workloads stayed pending and AWS CCM never came up.

## Error

```
Warning  FailedScheduling  ...  0/3 nodes are available: 3 node(s) had untolerated taint {node.cloudprovider.kubernetes.io/uninitialized: true}

helm-install-aws-cloud-controller-manager-xxxxx   Pending
```

## Root Cause

The uninitialized taint is expected in external cloud provider mode, but a bootstrap deadlock occurred:

- AWS CCM HelmChartConfig tolerations are applied only after the chart install job runs.
- The `helm-install-aws-cloud-controller-manager` job itself was not marked as bootstrap and could not schedule on uninitialized nodes.
- Because the install job never ran, CCM DaemonSet was never created.
- Because CCM never started, the uninitialized taint was never removed.

## Solution

Mark the AWS CCM `HelmChart` as bootstrap so the helm installer job can schedule during early cluster bring-up:

- set `spec.bootstrap: true` in `aws-cloud-controller-manager-chart.yaml`

Keep explicit CCM Helm values in `HelmChartConfig`:

- explicit `tolerations` for `node.cloudprovider.kubernetes.io/uninitialized:NoSchedule`
- explicit control-plane `nodeSelector`
- explicit CCM args for cluster identity and leadership:
  - `--cluster-name=<cluster_name>`
  - `--leader-elect=true`
  - `--cloud-provider=aws`

## Fix

Updated `control-plane-init.sh` to generate:

- `aws-cloud-controller-manager-chart.yaml` with `spec.bootstrap: true`
- `aws-cloud-controller-manager-config.yaml` with explicit `tolerations`, `nodeSelector`, and CCM args

Result: installer job schedules, AWS CCM DaemonSet is created, and node uninitialized taints are cleared without manual `kubectl taint` commands.


# Issue # 06

## Scenario

AWS EBS CSI Driver controller pods were restarting / failing readiness, so PVC provisioning would not work.

## Error

EBS CSI controller logs showed DNS failures when trying to call EC2 APIs (startup dry-run health check):

```
Failed health check (verify network connection and IAM credentials): dry-run EC2 API call failed:
Post "https://ec2.<region>.amazonaws.com/": dial tcp: lookup ec2.<region>.amazonaws.com on 10.43.0.10:53:
dial udp 10.43.0.10:53: connect: operation not permitted
```

## Root Cause

This was not an IAM policy issue.

Cluster networking/service routing was misconfigured:

- kube-proxy was disabled (`disable-kube-proxy: true`)
- Cilium was running in kube-proxy replacement mode (`kubeProxyReplacement: true`)
- but Cilium was configured with `k8sServiceHost: "localhost"`

With kube-proxy removed, that `k8sServiceHost` value can break service routing on worker nodes (including the CoreDNS Service IP `10.43.0.10`), which prevents pods from resolving AWS endpoints.

## Solution

1. Fix Cilium config so it points to the real Kubernetes API server IP (control-plane private IP), not localhost.
2. Restart Cilium so the change is applied.
3. Verify DNS from a worker pod (e.g. `nslookup ec2.<region>.amazonaws.com 10.43.0.10`).

## Fix

Cluster-side (immediate fix):

- Update `helmchartconfig/rke2-cilium` values:

  - `k8sServiceHost: "<control-plane-private-ip>"`
  - `k8sServicePort: "6443"`

- Restart Cilium:

  ```
  kubectl -n kube-system rollout restart ds/cilium
  ```

Repo-side (permanent fix for new clusters / rebuilds):

- Updated `control-plane-init.sh` to set:

  - `k8sServiceHost: "$PRIVATE_IP"`

- Re-enabled the `ebs-gp3` StorageClass manifest generation (the cluster had no StorageClass initially).

Result: DNS to CoreDNS works from worker pods, EBS CSI controller passes its EC2 dry-run health check, and the `ebs-gp3` StorageClass is available for dynamic provisioning.
