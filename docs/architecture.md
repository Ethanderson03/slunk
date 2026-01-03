# Slunk Architecture

## Overview

Slunk is a production-ready Slurm-on-Kubernetes system designed for large-scale GPU clusters. It provides:

- **Native K8s Integration**: Slurm components run as K8s workloads
- **GPU Optimization**: First-class support for H100 and B200 GPUs
- **High Availability**: HA for all control plane components
- **InfiniBand Support**: Full RDMA and GPUDirect support
- **Operator Pattern**: CRD-based cluster and job management

## Components

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           SLUNK CONTROL PLANE                               │
├─────────────────────────────────────────────────────────────────────────────┤
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐    │
│  │  slurmctld   │  │   slurmdbd   │  │   MariaDB    │  │    etcd      │    │
│  │ (StatefulSet)│  │ (StatefulSet)│  │ (StatefulSet)│  │ (StatefulSet)│    │
│  │   HA: 2+     │  │   HA: 2+     │  │   HA: 3+     │  │   HA: 3+     │    │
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
│  │                     Per-Node DaemonSets                              │   │
│  │  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐  │   │
│  │  │  slurmd  │ │  munge   │ │ gpu-op   │ │ ib-plugin│ │ lustre   │  │   │
│  │  └──────────┘ └──────────┘ └──────────┘ └──────────┘ └──────────┘  │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                             │
│  ┌─────────────────────────────┐  ┌─────────────────────────────────────┐  │
│  │   H100/B200 GPU Node        │  │         H100/B200 GPU Node          │  │
│  │   8x GPU + NVSwitch         │  │         8x GPU + NVSwitch           │  │
│  └─────────────────────────────┘  └─────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────────┘
```

### Control Plane

**slurmctld** (StatefulSet)
- Central management daemon
- Runs as HA pair (2+ replicas)
- Configless mode enabled for dynamic node registration
- Persistent state storage

**slurmdbd** (StatefulSet)
- Accounting database daemon
- Connects to MariaDB for job history
- Enables fair-share scheduling

**MariaDB** (StatefulSet)
- Stores accounting data
- HA configuration with replication

**etcd** (StatefulSet)
- Distributed state storage
- Used for HA coordination
- 3+ nodes for quorum

**Munge** (DaemonSet)
- Shared-key authentication
- Runs on all nodes

**slurmrestd** (Deployment)
- REST API for Slurm
- JWT authentication

**Operator** (Deployment)
- Manages SlurmCluster CRDs
- Handles SlurmJob submissions

### Compute Nodes

**slurmd** (DaemonSet)
- Runs on GPU nodes
- Manages job execution
- Uses configless mode

## Data Flow

### Job Submission Flow

```
1. User submits SlurmJob CRD
   │
   ▼
2. Operator receives reconcile event
   │
   ▼
3. Operator creates submit Job
   │
   ▼
4. Submit Job executes sbatch in slurmctld
   │
   ▼
5. slurmctld schedules job to slurmd nodes
   │
   ▼
6. slurmd executes job on GPU nodes
   │
   ▼
7. Operator monitors job status
   │
   ▼
8. Job completes, status updated
```

### Authentication Flow

```
1. Munge daemon runs on all nodes
   │
   ▼
2. Slurm components use munge for RPC auth
   │
   ▼
3. Shared munge.key distributed via K8s Secret
   │
   ▼
4. JWT tokens for REST API access
```

## Networking

### InfiniBand Integration

- Mellanox OFED drivers via DaemonSet
- RDMA device plugin for K8s
- Multus CNI for secondary networks
- NCCL optimized for NVSwitch topology

### Network Topology

```
┌─────────────────────────────────────────┐
│              Spine Switches             │
│         (InfiniBand NDR 400G)           │
└─────────────────────────────────────────┘
        │                   │
┌───────┴───────┐   ┌───────┴───────┐
│  Leaf Switch  │   │  Leaf Switch  │
└───────────────┘   └───────────────┘
    │   │   │           │   │   │
   GPU GPU GPU         GPU GPU GPU
   Node Node Node      Node Node Node
```

## Storage

### Lustre Integration

- Lustre CSI driver for dynamic provisioning
- Parallel filesystem for HPC workloads
- Mount points:
  - `/home` - User home directories
  - `/scratch` - Job scratch space
  - `/apps` - Shared applications

### Local Storage

- NVMe scratch on each node
- Job-specific ephemeral storage
- GPU-optimized I/O

## High Availability

### Control Plane HA

| Component  | Strategy                      |
|------------|-------------------------------|
| slurmctld  | Active/backup with shared state |
| slurmdbd   | Multiple replicas              |
| MariaDB    | Primary/replica replication   |
| etcd       | Raft consensus (3+ nodes)     |

### Failure Handling

- Automatic pod restart via K8s
- State preserved in PVCs
- Jobs resume after controller failover
- Node failures trigger job requeue

## Security

### Authentication

- Munge for inter-component auth
- JWT for REST API
- K8s RBAC for operator

### Network Security

- NetworkPolicies for isolation
- Service mesh compatible
- Encrypted secrets

## Scalability

### Tested Configurations

| Nodes | GPUs  | Jobs/day |
|-------|-------|----------|
| 16    | 128   | 10,000   |
| 64    | 512   | 50,000   |
| 256   | 2,048 | 100,000  |

### Optimization Tips

- Increase slurmctld resources for large clusters
- Use topology-aware scheduling
- Configure fair-share for multi-tenant
