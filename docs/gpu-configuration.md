# GPU Configuration Guide

This guide covers GPU configuration for Slunk, including H100 and B200 support.

## Prerequisites

- NVIDIA GPU Operator installed
- Node Feature Discovery (NFD) for GPU labels
- NVIDIA drivers compatible with your GPU model

## Supported GPUs

| GPU Model | Architecture | Memory | Supported |
|-----------|--------------|--------|-----------|
| H100 SXM  | Hopper       | 80GB   | Yes       |
| H100 PCIe | Hopper       | 80GB   | Yes       |
| B200 SXM  | Blackwell    | 192GB  | Yes       |
| B200 NVL  | Blackwell    | 192GB  | Yes       |
| A100      | Ampere       | 40/80GB| Yes       |

## GPU Detection

Slunk automatically detects GPUs using NVML. The detection script runs on each compute node:

```bash
# Manual detection
/etc/slurm/gpu-topology-detect.sh
```

This generates:
- GRES configuration for Slurm
- Kubernetes node labels
- Topology information

## Configuration

### Basic GPU Setup

```yaml
# values.yaml
slunk-compute:
  gpu:
    enabled: true
    nodeSelector:
      nvidia.com/gpu.present: "true"
    expectedCount: 8
```

### H100-Specific Configuration

```yaml
slunk-compute:
  gpu:
    enabled: true
    nodeSelector:
      nvidia.com/gpu.product: "NVIDIA-H100-80GB-HBM3"
    expectedCount: 8
    types:
      - h100
      - h100_sxm
      - h100_pcie
    nccl:
      enabled: true
      ibDisable: 0
      netGdrLevel: 5
      p2pLevel: "NVL"
```

### B200-Specific Configuration

```yaml
slunk-compute:
  gpu:
    enabled: true
    nodeSelector:
      nvidia.com/gpu.product: "NVIDIA-B200"
    expectedCount: 8
    types:
      - b200
      - b200_sxm
      - b200_nvl
    nccl:
      enabled: true
      ibDisable: 0
      netGdrLevel: 5
      p2pLevel: "NVL"
```

## GRES Configuration

Slunk auto-generates GRES configuration based on detected GPUs:

```bash
# Example generated gres.conf
AutoDetect=nvml
NodeName=gpu-node-[001-016] Name=gpu Type=h100 File=/dev/nvidia[0-7]
```

### Manual GRES Override

To override auto-detection:

```yaml
slunk-compute:
  gres:
    autoDetect: false
    config: |
      NodeName=gpu-node-001 Name=gpu Type=h100 File=/dev/nvidia[0-7]
      NodeName=gpu-node-002 Name=gpu Type=h100 File=/dev/nvidia[0-7]
```

## MIG Configuration

Multi-Instance GPU (MIG) is supported for H100 and B200:

```yaml
slunk-compute:
  gpu:
    mig:
      enabled: true
      strategy: mixed  # none, single, mixed
      profiles:
        - "1g.10gb"
        - "2g.20gb"
        - "3g.40gb"
```

### MIG Profiles

| Profile    | H100 SMs | H100 Memory | Use Case           |
|------------|----------|-------------|-------------------|
| 1g.10gb    | 14       | 10GB        | Inference         |
| 2g.20gb    | 28       | 20GB        | Small training    |
| 3g.40gb    | 42       | 40GB        | Medium training   |
| 4g.40gb    | 56       | 40GB        | Large training    |
| 7g.80gb    | 98       | 80GB        | Full GPU          |

## NVSwitch and NVLink

For multi-GPU nodes with NVSwitch:

```yaml
slunk-networking:
  nccl:
    enabled: true
    p2pDisable: 0
    p2pLevel: "NVL"  # Use NVLink for P2P
    shmDisable: 0
    nvlsEnable: 1    # NVLink SHARP
```

### Topology Detection

```bash
# Check GPU topology
nvidia-smi topo -m

# Check NVLink status
nvidia-smi nvlink -s
```

## Job Submission with GPUs

### Request GPUs in SlurmJob

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: gpu-job
spec:
  clusterRef:
    name: slunk
  partition: gpu
  nodes: 2
  gpusPerNode: 8
  script: |
    #!/bin/bash
    nvidia-smi
    python train.py
```

### SBATCH GPU Options

```bash
#!/bin/bash
#SBATCH --gres=gpu:h100:8
#SBATCH --nodes=4
#SBATCH --ntasks-per-node=8

srun python -m torch.distributed.run train.py
```

## GPU Health Monitoring

### DCGM Integration

Slunk integrates with NVIDIA DCGM for GPU health:

```yaml
slunk-monitoring:
  dcgm:
    enabled: true
    metrics:
      - DCGM_FI_DEV_GPU_TEMP
      - DCGM_FI_DEV_POWER_USAGE
      - DCGM_FI_DEV_GPU_UTIL
      - DCGM_FI_DEV_MEM_COPY_UTIL
      - DCGM_FI_DEV_NVLINK_BANDWIDTH_TOTAL
```

### Health Check Script

The node health check validates GPUs:

```bash
# Runs automatically in prolog
/etc/slurm/health-check.sh

# Checks:
# - All expected GPUs present
# - GPU temperature within limits
# - No ECC errors
# - NVLink connectivity
```

## Troubleshooting

### GPU Not Detected

```bash
# Check NVIDIA driver
nvidia-smi

# Check GPU Operator pods
kubectl get pods -n gpu-operator

# Check node labels
kubectl get node gpu-node-001 -o yaml | grep nvidia
```

### GRES Mismatch

```bash
# Regenerate GRES config
kubectl exec -it slunk-slurmd-xxxxx -- /etc/slurm/gpu-topology-detect.sh

# Restart slurmd
kubectl rollout restart daemonset/slunk-slurmd
```

### Poor GPU Performance

```bash
# Check GPU clocks
nvidia-smi -q -d CLOCK

# Check thermal throttling
nvidia-smi -q -d PERFORMANCE

# Check NVLink errors
nvidia-smi nvlink -e
```

## Best Practices

1. **Use exclusive node access** for training jobs to avoid GPU contention
2. **Enable NCCL debugging** for distributed training issues
3. **Monitor GPU temperature** to prevent thermal throttling
4. **Use topology-aware scheduling** for multi-node jobs
5. **Test with NCCL benchmarks** before production workloads
