# Slunk Quickstart Guide

Slunk is a production-ready Slurm-on-Kubernetes system optimized for H100 and B200 GPU clusters.

## Prerequisites

- Kubernetes 1.28+
- Helm 3.12+
- NVIDIA GPU Operator installed
- InfiniBand drivers (for IB clusters)
- Lustre client (for Lustre storage)

## Quick Installation

### 1. Add the Slunk Helm repository

```bash
helm repo add slunk https://charts.slunk.io
helm repo update
```

### 2. Create namespace

```bash
kubectl create namespace slunk
```

### 3. Generate secrets

```bash
# Generate munge key
dd if=/dev/urandom bs=1 count=1024 > munge.key
kubectl create secret generic slunk-munge-key \
  --from-file=munge.key=munge.key \
  -n slunk

# Generate JWT key
openssl rand -base64 64 > jwt.key
kubectl create secret generic slunk-jwt-key \
  --from-file=jwt.key=jwt.key \
  -n slunk

# Create database credentials
kubectl create secret generic slunk-db-credentials \
  --from-literal=root-password=$(openssl rand -base64 32) \
  --from-literal=password=$(openssl rand -base64 32) \
  -n slunk
```

### 4. Install Slunk

```bash
# Basic installation
helm install slunk slunk/slunk -n slunk

# Or with custom values
helm install slunk slunk/slunk -n slunk -f values.yaml
```

### 5. Verify installation

```bash
# Check pods
kubectl get pods -n slunk

# Check services
kubectl get svc -n slunk

# Check Slurm status
kubectl exec -it slunk-slurmctld-0 -n slunk -- sinfo
```

## Using the Operator

### Deploy a SlurmCluster

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmCluster
metadata:
  name: my-cluster
  namespace: slunk
spec:
  clusterName: my-cluster
  controller:
    replicas: 2
  compute:
    nodeSelector:
      nvidia.com/gpu.present: "true"
    gpuPerNode: 8
  networking:
    infiniband:
      enabled: true
```

### Submit a job

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: my-job
  namespace: slunk
spec:
  clusterRef:
    name: my-cluster
  partition: gpu
  nodes: 2
  gpusPerNode: 8
  time: "1:00:00"
  script: |
    #!/bin/bash
    srun hostname
    nvidia-smi
```

## Common Operations

### Scale compute nodes

Slunk automatically discovers GPU nodes based on labels. To add nodes:

```bash
kubectl label node gpu-node-new nvidia.com/gpu.present=true
```

### View cluster status

```bash
# Using kubectl
kubectl exec -it slunk-slurmctld-0 -n slunk -- sinfo

# View job queue
kubectl exec -it slunk-slurmctld-0 -n slunk -- squeue

# View accounting
kubectl exec -it slunk-slurmctld-0 -n slunk -- sacct
```

### Access Slurm REST API

```bash
# Port forward
kubectl port-forward svc/slunk-slurmrestd 6820:6820 -n slunk

# Get token
TOKEN=$(kubectl exec slunk-slurmctld-0 -n slunk -- \
  /etc/slurm/generate-token.sh)

# Query API
curl -H "X-SLURM-USER-TOKEN: $TOKEN" \
  http://localhost:6820/slurm/v0.0.39/jobs
```

## Next Steps

- [Architecture Guide](architecture.md)
- [GPU Configuration](gpu-configuration.md)
- [Networking Setup](networking.md)
- [Storage Configuration](storage.md)
- [Operator Guide](operator.md)
