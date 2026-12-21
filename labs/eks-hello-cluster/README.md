# EKS Hello Cluster

> Drive the full EKS cluster lifecycle — create, wait for `ACTIVE`, describe, tag, list, delete — on local Floci, with no AWS account and none of the ~10-minute control-plane wait.

## What it shows

- The EKS control-plane API (`create-cluster`, `describe-cluster`, `tag-resource`, `list-clusters`, `delete-cluster`) running against Floci instead of real AWS
- A cluster going `ACTIVE` in seconds instead of ~10 minutes, so you can iterate on EKS automation / IaC without burning time or money
- That the only change from a real-AWS script is `AWS_ENDPOINT_URL`
- **Bonus (real mode):** deploying an actual nginx workload with `kubectl` against the k3s node Floci stands up

## Stack

- Language / runtime: Bash + AWS CLI v2 (`kubectl` only for the optional bonus)
- AWS services used: EKS
- Anything else worth knowing: see "What Floci's EKS supports" below — the supported surface is the control-plane API; the kubectl bonus needs Docker CLI access and a real-mode cluster

## Run it

Assumes Floci is running on `localhost:4566`. If not:

```bash
docker run -d --name floci -p 4566:4566 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -u root floci/floci:latest
```

(or just `floci start` if you have the CLI). Then:

```bash
chmod +x run.sh deploy-workload.sh teardown.sh
./run.sh            # the core lab — create, describe, tag, list
./deploy-workload.sh   # optional bonus — kubectl deploy (real mode; see caveats)
./teardown.sh
```

## Operations covered

This lab exercises `CreateCluster`, `DescribeCluster`, `ListClusters`, `TagResource`,
`ListTagsForResource` and `DeleteCluster`. Floci supports additional EKS operations;
see the [current EKS documentation](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)
for their scope and limitations.

## How it works

`run.sh` is the normal EKS control-plane workflow with `AWS_ENDPOINT_URL=http://localhost:4566` exported up front:

```bash
aws eks create-cluster --name hello-cluster \
  --role-arn arn:aws:iam::000000000000:role/eks-role \
  --resources-vpc-config subnetIds=[],securityGroupIds=[] \
  --kubernetes-version 1.29
```

On real AWS that role and VPC config have to exist first. Floci accepts empty subnet/SG
sets, so you skip the IAM/VPC setup and get a cluster object immediately. The script then
polls `describe-cluster` until `status == ACTIVE`, tags the cluster and reads the tags
back, and confirms it appears in `list-clusters`.

The endpoint override is the whole trick — same as every other Floci lab:

```bash
export AWS_ENDPOINT_URL=http://localhost:4566
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
```

Drop `AWS_ENDPOINT_URL` and the same script targets your real account.

### The bonus: kubectl against the k3s node

In real mode (`FLOCI_SERVICES_EKS_MOCK=false`, the default), Floci runs a
`rancher/k3s` container per cluster. The bonus needs the Docker CLI, `kubectl`, a
local Docker daemon, and outbound access to pull k3s, nginx and the curl image.
Run Floci as root with the Docker socket mounted, as shown above, or use
`docker compose up -d` from this folder.

`deploy-workload.sh` reads the k3s admin kubeconfig using `docker exec` and replaces
its API server port with the host port returned by `docker port`. This gives the
host a direct connection to the local cluster with its admin client certificate.
It writes a private `kubeconfig-<cluster>` file alongside the script and explicitly
uses the `default` namespace. An existing `KUBECONFIG` environment variable is
ignored so the bonus and teardown consistently target the lab's cluster.

```bash
./deploy-workload.sh
export KUBECONFIG="$PWD/kubeconfig-hello-cluster"
kubectl --namespace=default get pods
./teardown.sh
```

Teardown uses only that lab kubeconfig for workload deletion, deletes the cluster
through Floci, waits for deletion and removes the kubeconfig. AWS API errors are
reported; a failed deletion leaves the kubeconfig available for diagnosis.

For an API-only cluster without k3s, set `FLOCI_SERVICES_EKS_MOCK=true` on Floci.
The control-plane lab works in this mode; the workload bonus needs real mode.

## Try changing...

- **Tag-driven inventory:** add more `tag-resource` calls and build a `list-clusters` +
  `list-tags-for-resource` report that groups clusters by `team`.
- **Two clusters:** run `CLUSTER=staging ./run.sh` alongside the default and prove
  `aws eks list-clusters` shows both.
- **Pin a version:** run `CLUSTER=version-demo K8S_VERSION=1.30 ./run.sh` and confirm it via `describe-cluster`.
- **Go declarative:** express the cluster as Terraform (`aws_eks_cluster`) pointed at the
  Floci endpoint and `terraform apply` it instead of the CLI.
- **Bonus, scaled:** once `deploy-workload.sh` reaches the cluster, bump `replicas` in
  `k8s/nginx.yaml` and re-apply, or break it on purpose with `image: nginx:doesnotexist`
  and watch `ImagePullBackOff` — the same failure you'd debug on real EKS.

## Author

[allensanborn](https://github.com/allensanborn)
