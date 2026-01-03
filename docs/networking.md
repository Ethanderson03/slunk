# Networking Guide

This guide covers network configuration for Slunk, including InfiniBand and NCCL optimization.

## Overview

Slunk supports multiple networking modes:

| Mode | Use Case | Performance |
|------|----------|-------------|
| Ethernet | Development/Testing | ~100 Gbps |
| InfiniBand | Production HPC | ~400 Gbps (NDR) |
| RoCE v2 | Cloud environments | ~100-200 Gbps |

## InfiniBand Configuration

### Prerequisites

- Mellanox OFED drivers installed
- InfiniBand HCAs present on nodes
- Fabric configured with Subnet Manager

### Enable InfiniBand

```yaml
# values.yaml
slunk-networking:
  infiniband:
    enabled: true
    devicePlugin:
      enabled: true
      config:
        resources:
          - resourceName: "rdma/hca_shared_devices_a"
            rdmaHcaMax: 1000
            devices:
              - "mlx5_0"
              - "mlx5_1"
```

### Multi-Rail Configuration

For nodes with multiple HCAs:

```yaml
slunk-networking:
  infiniband:
    enabled: true
    devicePlugin:
      config:
        resources:
          - resourceName: "rdma/hca_shared_devices_a"
            rdmaHcaMax: 500
            devices:
              - "mlx5_0"
              - "mlx5_1"
              - "mlx5_2"
              - "mlx5_3"
          - resourceName: "rdma/hca_shared_devices_b"
            rdmaHcaMax: 500
            devices:
              - "mlx5_4"
              - "mlx5_5"
              - "mlx5_6"
              - "mlx5_7"
```

## NCCL Configuration

NCCL (NVIDIA Collective Communications Library) is critical for distributed training performance.

### Basic NCCL Setup

```yaml
slunk-networking:
  nccl:
    enabled: true
    # InfiniBand HCA list
    ibHcaList: "mlx5_0,mlx5_1,mlx5_2,mlx5_3"
    # Disable IB (0 = use IB)
    ibDisable: 0
    # GDR level for GPUDirect RDMA
    netGdrLevel: 5
```

### Advanced NCCL Tuning

```yaml
slunk-networking:
  nccl:
    enabled: true
    # IB configuration
    ibHcaList: "mlx5_0,mlx5_1,mlx5_2,mlx5_3,mlx5_4,mlx5_5,mlx5_6,mlx5_7"
    ibDisable: 0
    ibGidIndex: 3  # RoCE v2 GID index
    ibTimeout: 23
    ibRetry: 7

    # P2P configuration
    p2pDisable: 0
    p2pLevel: "NVL"  # LOC, NVL, PIX, PXB, PHB, SYS

    # Shared memory
    shmDisable: 0
    shmLocality: 1

    # GPUDirect RDMA
    netGdrLevel: 5
    netGdrRead: 1

    # Algorithm tuning
    algo: ""       # TREE, RING, or auto
    proto: ""      # LL, LL128, SIMPLE
    nChannels: 0   # Auto-detect

    # NVLS (NVLink SHARP)
    nvlsEnable: 1

    # Debugging
    debug: "WARN"  # OFF, VERSION, WARN, INFO
    debugSubsys: ""
```

### NCCL Environment Variables

The following environment variables are set in jobs:

```bash
# InfiniBand
NCCL_IB_HCA=mlx5_0,mlx5_1,mlx5_2,mlx5_3
NCCL_IB_DISABLE=0
NCCL_IB_GID_INDEX=3
NCCL_IB_TIMEOUT=23
NCCL_IB_RETRY_CNT=7

# GPUDirect RDMA
NCCL_NET_GDR_LEVEL=5
NCCL_NET_GDR_READ=1

# P2P/NVLink
NCCL_P2P_DISABLE=0
NCCL_P2P_LEVEL=NVL
NCCL_NVLS_ENABLE=1

# Shared memory
NCCL_SHM_DISABLE=0
NCCL_SHM_LOCALITY=1
```

## Multus CNI

Multus enables multiple network interfaces per pod.

### Enable Multus

```yaml
slunk-networking:
  multus:
    enabled: true
    defaultNetworks:
      - name: cluster-network
```

### Network Attachment Definitions

```yaml
slunk-networking:
  multus:
    enabled: true
    networks:
      - name: infiniband
        type: macvlan
        master: ib0
        ipam:
          type: whereabouts
          range: "10.128.0.0/16"
      - name: storage
        type: macvlan
        master: eth1
        ipam:
          type: static
```

## Network Topology

### Fat-Tree Topology

Standard fat-tree for large clusters:

```yaml
slunk-networking:
  topology:
    enabled: true
    type: fat_tree
    config: |
      SwitchName=spine-[1-4] Nodes=leaf-[1-16]
      SwitchName=leaf-1 Nodes=gpu-node-[001-008]
      SwitchName=leaf-2 Nodes=gpu-node-[009-016]
      # ... more leaves
```

### Dragonfly Topology

For larger clusters with dragonfly topology:

```yaml
slunk-networking:
  topology:
    enabled: true
    type: dragonfly
```

## GPUDirect RDMA

GPUDirect RDMA enables direct GPU-to-GPU communication over InfiniBand.

### Requirements

- NVIDIA peer memory module loaded
- GPUDirect-capable InfiniBand HCAs
- CUDA 11.0+

### Enable GPUDirect

```yaml
slunk-networking:
  gpuDirect:
    enabled: true
    rdma: true
    storage: false  # GPUDirect Storage
```

### Verify GPUDirect

```bash
# Check peer memory
lsmod | grep nvidia_peermem

# Test GPUDirect RDMA
/usr/local/bin/perftest/ib_write_bw -d mlx5_0 --use_cuda=0
```

## Network Policies

### Default Policies

Slunk creates NetworkPolicies for security:

```yaml
slunk-networking:
  networkPolicies:
    enabled: true
    # Allow Slurm components to communicate
    allowSlurm: true
    # Allow access from monitoring namespace
    allowMonitoring: true
    # Custom policies
    custom: []
```

### Custom Policies

```yaml
slunk-networking:
  networkPolicies:
    custom:
      - name: allow-external-api
        podSelector:
          matchLabels:
            app: slurmrestd
        ingress:
          - from:
              - namespaceSelector:
                  matchLabels:
                    name: api-gateway
            ports:
              - port: 6820
```

## Troubleshooting

### InfiniBand Issues

```bash
# Check IB devices
ibstat

# Check IB connectivity
ibping -S  # Server
ibping -C mlx5_0 <server-lid>  # Client

# Check port errors
perfquery -x
```

### NCCL Issues

```bash
# Enable NCCL debug
export NCCL_DEBUG=INFO
export NCCL_DEBUG_SUBSYS=INIT,NET

# Run NCCL test
srun --ntasks-per-node=8 /usr/local/bin/all_reduce_perf -b 8 -e 1G -g 1
```

### Network Performance

```bash
# IB bandwidth test
ib_write_bw -d mlx5_0 -F

# RDMA latency test
ib_write_lat -d mlx5_0 -F

# NCCL bandwidth test (all GPUs)
srun --ntasks-per-node=8 /usr/local/bin/all_reduce_perf -b 1M -e 8G -f 2 -g 1
```

## Performance Tuning

### Recommended Settings for H100/B200

```yaml
slunk-networking:
  nccl:
    enabled: true
    ibHcaList: "mlx5_0,mlx5_1,mlx5_2,mlx5_3,mlx5_4,mlx5_5,mlx5_6,mlx5_7"
    ibDisable: 0
    p2pDisable: 0
    p2pLevel: "NVL"
    netGdrLevel: 5
    netGdrRead: 1
    nvlsEnable: 1
    shmLocality: 1
```

### Expected Performance

| Configuration | AllReduce BW | Latency |
|--------------|--------------|---------|
| 8x H100, NVLink | ~450 GB/s | <10 us |
| 2 nodes, IB NDR | ~50 GB/s | ~5 us |
| 4 nodes, IB NDR | ~45 GB/s | ~10 us |
| 8 nodes, IB NDR | ~40 GB/s | ~15 us |
