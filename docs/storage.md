# Storage Configuration Guide

This guide covers storage configuration for Slunk, including Lustre and local NVMe.

## Overview

Slunk supports multiple storage backends:

| Storage Type | Use Case | Performance |
|--------------|----------|-------------|
| Lustre | Shared filesystem, large datasets | High throughput |
| GPFS/Spectrum Scale | Enterprise HPC | High throughput |
| Local NVMe | Scratch, checkpoints | Lowest latency |
| NFS | Small clusters, development | Moderate |

## Lustre Integration

### Prerequisites

- Lustre client packages installed on nodes
- Lustre filesystem accessible from cluster
- Lustre CSI driver deployed

### Enable Lustre

```yaml
# values.yaml
slunk-storage:
  lustre:
    enabled: true
    mgs:
      address: "lustre-mgs.storage.svc"
    filesystems:
      - name: home
        fsname: home
        mountPath: /home
      - name: scratch
        fsname: scratch
        mountPath: /scratch
      - name: datasets
        fsname: datasets
        mountPath: /datasets
        options: "ro,noatime"
```

### Lustre CSI Driver

The Lustre CSI driver is automatically deployed:

```yaml
slunk-storage:
  lustre:
    csi:
      enabled: true
      image:
        repository: lustre/lustre-csi-driver
        tag: "v0.1.0"
      storageClass:
        create: true
        name: lustre
        reclaimPolicy: Retain
```

### Mount Options

```yaml
slunk-storage:
  lustre:
    filesystems:
      - name: scratch
        fsname: scratch
        mountPath: /scratch
        options: "flock,noatime,lazystatfs"
```

Common mount options:
- `flock` - Enable file locking
- `noatime` - Don't update access times
- `lazystatfs` - Lazy stat operations
- `user_xattr` - Enable extended attributes

## Local Storage

### NVMe Scratch

Configure local NVMe for job scratch space:

```yaml
slunk-storage:
  local:
    enabled: true
    scratch:
      enabled: true
      path: /scratch/local
      sizeLimit: 1Ti
    # Use hostPath for local storage
    hostPath:
      enabled: true
      paths:
        - name: nvme0
          path: /dev/nvme0n1
          mountPath: /scratch/nvme0
```

### Ephemeral Storage

For job-specific ephemeral storage:

```yaml
slunk-storage:
  ephemeral:
    enabled: true
    storageClass: fast-nvme
    size: 500Gi
    # Clean up after job
    cleanup: true
```

## Storage Classes

### Default Storage Classes

```yaml
slunk-storage:
  storageClasses:
    - name: lustre-scratch
      provisioner: lustre.csi.io
      parameters:
        mgs: "lustre-mgs.storage.svc"
        fsname: "scratch"
      reclaimPolicy: Delete
      volumeBindingMode: Immediate

    - name: fast-nvme
      provisioner: kubernetes.io/no-provisioner
      volumeBindingMode: WaitForFirstConsumer
      reclaimPolicy: Delete
```

### Using Storage in Jobs

```yaml
apiVersion: slunk.io/v1alpha1
kind: SlurmJob
metadata:
  name: training-job
spec:
  clusterRef:
    name: slunk
  workingDir: /scratch/jobs/${SLURM_JOB_ID}
  script: |
    #!/bin/bash
    # Create job directory
    mkdir -p $SLURM_SUBMIT_DIR/results

    # Use local NVMe for checkpoints
    export CHECKPOINT_DIR=/scratch/local/$SLURM_JOB_ID
    mkdir -p $CHECKPOINT_DIR

    python train.py --checkpoint-dir $CHECKPOINT_DIR

    # Copy results to shared storage
    cp -r $CHECKPOINT_DIR/final_model $SLURM_SUBMIT_DIR/results/
```

## Mount Points

### Standard Mount Points

| Path | Purpose | Type |
|------|---------|------|
| `/home` | User home directories | Lustre |
| `/scratch` | Job scratch space | Lustre |
| `/apps` | Shared applications | Lustre (RO) |
| `/datasets` | Training datasets | Lustre (RO) |
| `/scratch/local` | Node-local scratch | NVMe |

### Configure Mounts

```yaml
slunk-storage:
  mounts:
    - name: home
      path: /home
      source: lustre://mgs/home
      options: "rw,flock"
    - name: scratch
      path: /scratch
      source: lustre://mgs/scratch
      options: "rw,noatime"
    - name: apps
      path: /apps
      source: lustre://mgs/apps
      options: "ro,noatime"
    - name: datasets
      path: /datasets
      source: lustre://mgs/datasets
      options: "ro,noatime,lazystatfs"
```

## Quotas

### Lustre Quotas

```yaml
slunk-storage:
  lustre:
    quotas:
      enabled: true
      # Default user quota
      userDefault: 1Ti
      # Default group quota
      groupDefault: 10Ti
      # Per-project quotas
      projects:
        - name: ml-training
          quota: 100Ti
        - name: inference
          quota: 10Ti
```

### Enforce Quotas

```bash
# Set user quota
lfs setquota -u user1 -b 1T -B 1.1T /scratch

# Set project quota
lfs setquota -p 1001 -b 100T -B 110T /scratch

# Check quota
lfs quota -u user1 /scratch
```

## Data Management

### Job Prolog/Epilog

Storage setup in job prolog:

```bash
# prolog.sh
#!/bin/bash
JOB_DIR=/scratch/jobs/${SLURM_JOB_ID}
LOCAL_DIR=/scratch/local/${SLURM_JOB_ID}

# Create job directories
mkdir -p $JOB_DIR
mkdir -p $LOCAL_DIR

# Set permissions
chown -R ${SLURM_JOB_USER}:${SLURM_JOB_USER} $JOB_DIR
chown -R ${SLURM_JOB_USER}:${SLURM_JOB_USER} $LOCAL_DIR
```

Cleanup in job epilog:

```bash
# epilog.sh
#!/bin/bash
LOCAL_DIR=/scratch/local/${SLURM_JOB_ID}

# Clean up local scratch
rm -rf $LOCAL_DIR
```

### Checkpoint Management

```yaml
slunk-storage:
  checkpoints:
    enabled: true
    path: /scratch/checkpoints
    retention: 7d
    # Auto-sync to shared storage
    sync:
      enabled: true
      interval: 1h
      destination: /scratch/archive/checkpoints
```

## Performance Tuning

### Lustre Striping

For large files (models, datasets):

```bash
# Set stripe count for directory
lfs setstripe -c 8 -S 4M /scratch/large_files

# Check striping
lfs getstripe /scratch/large_files
```

### I/O Optimization

```yaml
slunk-storage:
  lustre:
    tuning:
      # Max cached MB per OST
      maxCachedMb: 256
      # Readahead
      maxReadAheadMb: 256
      maxReadAheadPerFileMb: 64
      # Write settings
      checksumPages: 0  # Disable for performance
```

## Troubleshooting

### Mount Issues

```bash
# Check Lustre mounts
mount | grep lustre

# Check Lustre client status
lctl get_param llite.*.stats

# Remount
umount /scratch
mount -t lustre mgs@tcp:/scratch /scratch
```

### Performance Issues

```bash
# Check OST load
lfs df -h

# Check I/O stats
lctl get_param llite.*.stats | grep -E "read|write"

# Identify hot OSTs
lctl get_param osc.*.stats
```

### Storage Full

```bash
# Check space
lfs df -h

# Find large files
lfs find /scratch -size +100G

# Check user usage
lfs quota -u $USER /scratch
```

## Best Practices

1. **Use local NVMe** for checkpoints during training
2. **Stripe large files** across multiple OSTs
3. **Use read-only mounts** for datasets
4. **Set appropriate quotas** per project
5. **Clean up job directories** in epilog
6. **Monitor I/O patterns** with DCGM and Prometheus
