# Kubernetes Operator Guide

This guide covers the Slunk Kubernetes Operator for managing Slurm clusters and jobs via CRDs.

## Overview

The Slunk Operator provides:

- **SlurmCluster CRD**: Declarative cluster management
- **SlurmJob CRD**: Kubernetes-native job submission
- **Automatic reconciliation**: Self-healing clusters
- **Status reporting**: Job and cluster status via kubectl

## Installation

### Install with Helm

```bash
# Add Slunk repo
helm repo add slunk https://charts.slunk.io

# Install operator
helm install slunk-operator slunk/slunk-operator -n slunk-system --create-namespace
```

### Verify Installation

```bash
# Check operator pod
kubectl get pods -n slunk-system

# Check CRDs
kubectl get crds | grep slunk

# Expected output:
# slurmclusters.slunk.io
# slurmjobs.slunk.io
```

## SlurmCluster CRD

### Create a Cluster

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmCluster
metadata:
  name: gpu-cluster
  namespace: slunk
spec:
  clusterName: gpu-cluster

  controller:
    replicas: 2
    image:
      repository: slunk/slurmctld
      tag: "24.05"
    resources:
      requests:
        cpu: 2
        memory: 4Gi
      limits:
        cpu: 4
        memory: 8Gi
    storageSize: 20Gi

  database:
    enabled: true
    replicas: 1
    storageSize: 50Gi

  compute:
    nodeSelector:
      nvidia.com/gpu.present: "true"
    gpuPerNode: 8

  networking:
    infiniband:
      enabled: true
      devices:
        - mlx5_0
        - mlx5_1
    nccl:
      enabled: true

  storage:
    lustre:
      enabled: true
      mgsAddress: "lustre-mgs.storage.svc"
      mounts:
        - name: home
          path: /home
          fsname: home
        - name: scratch
          path: /scratch
          fsname: scratch
```

### Cluster Spec Reference

| Field | Type | Description |
|-------|------|-------------|
| `spec.clusterName` | string | Slurm cluster name |
| `spec.controller.replicas` | int | Number of slurmctld replicas |
| `spec.controller.image` | object | Container image configuration |
| `spec.controller.resources` | object | Resource requests/limits |
| `spec.controller.storageSize` | string | PVC size for state |
| `spec.database.enabled` | bool | Enable slurmdbd |
| `spec.database.storageSize` | string | MariaDB PVC size |
| `spec.compute.nodeSelector` | map | Node selector for slurmd |
| `spec.compute.gpuPerNode` | int | Expected GPUs per node |
| `spec.networking.infiniband.enabled` | bool | Enable IB support |
| `spec.storage.lustre.enabled` | bool | Enable Lustre mounts |
| `spec.suspend` | bool | Suspend cluster |

### Cluster Status

```bash
# Get cluster status
kubectl get slurmcluster gpu-cluster -n slunk

# Detailed status
kubectl describe slurmcluster gpu-cluster -n slunk

# Watch status changes
kubectl get slurmcluster -n slunk -w
```

Status fields:

| Field | Description |
|-------|-------------|
| `status.phase` | Current phase (Pending, Creating, Running, Degraded, Failed) |
| `status.controllerStatus` | Controller health (Ready, NotReady) |
| `status.databaseStatus` | Database health |
| `status.readyNodes` | Number of ready compute nodes |
| `status.totalNodes` | Total compute nodes |

## SlurmJob CRD

### Submit a Job

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: training-job
  namespace: slunk
spec:
  clusterRef:
    name: gpu-cluster

  name: "pytorch-training"
  partition: "gpu"
  nodes: 4
  gpusPerNode: 8
  tasksPerNode: 8
  cpusPerTask: 16
  time: "24:00:00"
  exclusiveNodes: true

  workingDir: "/scratch/jobs"
  output: "/scratch/jobs/%j/output.log"
  error: "/scratch/jobs/%j/error.log"

  env:
    - name: MASTER_PORT
      value: "29500"
    - name: NCCL_DEBUG
      value: "WARN"

  script: |
    #!/bin/bash
    source /etc/slurm/nccl.conf

    srun python -m torch.distributed.run \
      --nproc_per_node=$SLURM_GPUS_PER_NODE \
      --nnodes=$SLURM_NNODES \
      train.py

  ttlSecondsAfterFinished: 86400
```

### Job Spec Reference

| Field | Type | Description |
|-------|------|-------------|
| `spec.clusterRef.name` | string | Target SlurmCluster |
| `spec.name` | string | Job name |
| `spec.partition` | string | Slurm partition |
| `spec.nodes` | int | Number of nodes |
| `spec.gpusPerNode` | int | GPUs per node |
| `spec.tasksPerNode` | int | Tasks per node |
| `spec.cpusPerTask` | int | CPUs per task |
| `spec.time` | string | Time limit (HH:MM:SS) |
| `spec.memory` | string | Memory per node |
| `spec.exclusiveNodes` | bool | Exclusive node access |
| `spec.qos` | string | Quality of Service |
| `spec.account` | string | Account to charge |
| `spec.workingDir` | string | Working directory |
| `spec.output` | string | stdout file path |
| `spec.error` | string | stderr file path |
| `spec.env` | array | Environment variables |
| `spec.script` | string | Job script |
| `spec.scriptConfigMapRef` | object | Script from ConfigMap |
| `spec.ttlSecondsAfterFinished` | int | Cleanup TTL |
| `spec.suspend` | bool | Suspend job |

### Job Status

```bash
# Get job status
kubectl get slurmjob training-job -n slunk

# Example output:
# NAME           CLUSTER       JOB ID   STATE     NODES   GPUS   AGE
# training-job   gpu-cluster   12345    RUNNING   4       8      5m

# Detailed status
kubectl describe slurmjob training-job -n slunk
```

Status fields:

| Field | Description |
|-------|-------------|
| `status.phase` | Job phase (Pending, Submitted, Running, Completed, Failed) |
| `status.jobId` | Slurm job ID |
| `status.state` | Slurm job state |
| `status.nodeList` | Allocated nodes |
| `status.startTime` | Job start time |
| `status.endTime` | Job end time |
| `status.exitCode` | Exit code (when complete) |

### Job from ConfigMap

For complex scripts, use a ConfigMap:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: training-script
  namespace: slunk
data:
  script.sh: |
    #!/bin/bash
    #SBATCH --job-name=training

    source /etc/slurm/nccl.conf
    python train.py
---
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: training-job
  namespace: slunk
spec:
  clusterRef:
    name: gpu-cluster
  partition: gpu
  nodes: 4
  gpusPerNode: 8
  time: "24:00:00"
  scriptConfigMapRef:
    name: training-script
    key: script.sh
```

## Common Operations

### Scale Cluster

```yaml
# Update replicas
kubectl patch slurmcluster gpu-cluster -n slunk \
  --type merge -p '{"spec":{"controller":{"replicas":3}}}'
```

### Suspend Cluster

```yaml
# Suspend (scale to zero)
kubectl patch slurmcluster gpu-cluster -n slunk \
  --type merge -p '{"spec":{"suspend":true}}'

# Resume
kubectl patch slurmcluster gpu-cluster -n slunk \
  --type merge -p '{"spec":{"suspend":false}}'
```

### Cancel Job

```bash
# Delete SlurmJob (cancels in Slurm)
kubectl delete slurmjob training-job -n slunk
```

### View Job Logs

```bash
# Get pod running job submission
kubectl logs -l slunk.io/job=training-job -n slunk
```

## Operator Configuration

### Helm Values

```yaml
# values.yaml for slunk-operator
replicaCount: 2

leaderElection:
  enabled: true

resources:
  requests:
    cpu: 100m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 256Mi

metrics:
  enabled: true
  port: 8080

logging:
  level: info
  encoder: json
```

### Watch Namespaces

By default, the operator watches all namespaces. To limit:

```yaml
watch:
  namespaces:
    - slunk
    - ml-jobs
```

## Troubleshooting

### Cluster Not Ready

```bash
# Check operator logs
kubectl logs -n slunk-system -l app.kubernetes.io/name=slunk-operator

# Check cluster events
kubectl describe slurmcluster gpu-cluster -n slunk

# Check component pods
kubectl get pods -n slunk -l app.kubernetes.io/part-of=slunk
```

### Job Stuck in Pending

```bash
# Check SlurmJob status
kubectl describe slurmjob training-job -n slunk

# Check Slurm queue
kubectl exec -it slunk-slurmctld-0 -n slunk -- squeue -l

# Check for resource issues
kubectl exec -it slunk-slurmctld-0 -n slunk -- sinfo -N -l
```

### Job Failed

```bash
# Check job status
kubectl get slurmjob training-job -n slunk -o yaml

# Check job output
kubectl exec -it slunk-slurmctld-0 -n slunk -- \
  cat /scratch/jobs/<job-id>/output.log

# Check Slurm accounting
kubectl exec -it slunk-slurmctld-0 -n slunk -- \
  sacct -j <job-id> --format=JobID,State,ExitCode,Reason
```

## Best Practices

1. **Use namespaces** to organize clusters and jobs by team/project
2. **Set resource limits** on the operator to prevent runaway
3. **Enable metrics** for monitoring operator health
4. **Use ConfigMaps** for complex job scripts
5. **Set TTL** on jobs to auto-cleanup completed jobs
6. **Use finalizers** (default) to ensure proper cleanup
7. **Monitor operator logs** for reconciliation issues
