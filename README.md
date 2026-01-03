# Slunk - Slurm on Kubernetes for GPU Clusters

Production-ready Slurm deployment on Kubernetes, optimized for H100 and B200 GPU clusters with InfiniBand networking and Lustre storage.

## Features

- **Native K8s Integration**: Slurm components run as StatefulSets, DaemonSets, and Deployments
- **GPU Optimization**: First-class support for NVIDIA H100 and B200 GPUs with MIG, NVSwitch, and NVLink
- **High Availability**: HA configuration for slurmctld, slurmdbd, MariaDB, and etcd
- **InfiniBand Support**: Full RDMA and GPUDirect RDMA support with NCCL optimization
- **Kubernetes Operator**: CRD-based cluster and job management
- **Helm Charts**: Modular, customizable deployment

## Quick Start

### Prerequisites

- Kubernetes 1.28+
- Helm 3.12+
- NVIDIA GPU Operator
- InfiniBand drivers (for IB clusters)

### Installation

```bash
# Add Helm repo
helm repo add slunk https://charts.slunk.io
helm repo update

# Create namespace
kubectl create namespace slunk

# Generate secrets
dd if=/dev/urandom bs=1 count=1024 > munge.key
kubectl create secret generic slunk-munge-key --from-file=munge.key -n slunk

openssl rand -base64 64 > jwt.key
kubectl create secret generic slunk-jwt-key --from-file=jwt.key -n slunk

kubectl create secret generic slunk-db-credentials \
  --from-literal=root-password=$(openssl rand -base64 32) \
  --from-literal=password=$(openssl rand -base64 32) \
  -n slunk

# Install Slunk
helm install slunk slunk/slunk -n slunk
```

### Verify Installation

```bash
kubectl get pods -n slunk
kubectl exec -it slunk-slurmctld-0 -n slunk -- sinfo
```

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           SLUNK CONTROL PLANE                               │
├─────────────────────────────────────────────────────────────────────────────┤
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐    │
│  │  slurmctld   │  │   slurmdbd   │  │   MariaDB    │  │    etcd      │    │
│  │ (StatefulSet)│  │ (StatefulSet)│  │ (StatefulSet)│  │ (StatefulSet)│    │
│  └──────────────┘  └──────────────┘  └──────────────┘  └──────────────┘    │
│                                                                             │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐                      │
│  │    Munge     │  │  slurmrestd  │  │   Operator   │                      │
│  │ (DaemonSet)  │  │ (Deployment) │  │ (Deployment) │                      │
│  └──────────────┘  └──────────────┘  └──────────────┘                      │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│                           GPU COMPUTE NODES                                  │
├─────────────────────────────────────────────────────────────────────────────┤
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │  slurmd (DaemonSet) │ munge │ gpu-operator │ ib-plugin │ lustre    │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│  ┌─────────────────────────────┐  ┌─────────────────────────────────────┐  │
│  │   H100 Node (8x GPU)        │  │         B200 Node (8x GPU)          │  │
│  └─────────────────────────────┘  └─────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Helm Charts

| Chart | Description |
|-------|-------------|
| `slunk` | Umbrella chart (installs everything) |
| `slunk-controller` | slurmctld + slurmdbd |
| `slunk-compute` | slurmd DaemonSet |
| `slunk-auth` | Munge + JWT authentication |
| `slunk-database` | MariaDB for accounting |
| `slunk-etcd` | etcd cluster for state |
| `slunk-networking` | InfiniBand + Multus + NCCL |
| `slunk-storage` | Lustre CSI integration |
| `slunk-monitoring` | Prometheus + Grafana |
| `slunk-operator` | Kubernetes Operator |

## Kubernetes Operator

Submit jobs via CRDs:

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: training-job
spec:
  clusterRef:
    name: slunk
  partition: gpu
  nodes: 4
  gpusPerNode: 8
  time: "24:00:00"
  script: |
    #!/bin/bash
    srun python -m torch.distributed.run train.py
```

## Example Configurations

### H100 Cluster

```yaml
slunk-compute:
  gpu:
    nodeSelector:
      nvidia.com/gpu.product: "NVIDIA-H100-80GB-HBM3"
    expectedCount: 8

slunk-networking:
  infiniband:
    enabled: true
  nccl:
    enabled: true
    ibHcaList: "mlx5_0,mlx5_1,mlx5_2,mlx5_3"
```

### B200 Cluster

```yaml
slunk-compute:
  gpu:
    nodeSelector:
      nvidia.com/gpu.product: "NVIDIA-B200"
    expectedCount: 8

slunk-networking:
  nccl:
    p2pLevel: "NVL"
    netGdrLevel: 5
```

## Documentation

- [Quickstart Guide](docs/quickstart.md)
- [Architecture](docs/architecture.md)
- [GPU Configuration](docs/gpu-configuration.md)
- [Networking](docs/networking.md)
- [Storage](docs/storage.md)
- [Operator Guide](docs/operator.md)

## Directory Structure

```
slunk/
├── charts/                 # Helm charts
│   ├── slunk/             # Umbrella chart
│   ├── slunk-controller/  # slurmctld + slurmdbd
│   ├── slunk-compute/     # slurmd DaemonSet
│   ├── slunk-auth/        # Authentication
│   ├── slunk-database/    # MariaDB
│   ├── slunk-etcd/        # etcd
│   ├── slunk-networking/  # InfiniBand + NCCL
│   ├── slunk-storage/     # Lustre CSI
│   ├── slunk-monitoring/  # Prometheus + Grafana
│   └── slunk-operator/    # Kubernetes Operator
├── operator/              # Operator source code
├── images/                # Container Dockerfiles
├── configs/               # Configuration templates
├── scripts/               # Helper scripts
├── examples/              # Example configurations
└── docs/                  # Documentation
```

## License

Apache 2.0
