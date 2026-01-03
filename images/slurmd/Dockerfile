# Slunk Compute Image - slurmd
# Slurm compute daemon with GPU support

ARG BASE_IMAGE=slunk/base:latest
FROM ${BASE_IMAGE}

LABEL component="slurmd" \
      description="Slurm compute daemon for Slunk with GPU support"

# Install compute node dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Job execution
    openmpi-bin \
    libopenmpi-dev \
    # InfiniBand support
    ibverbs-utils \
    libibverbs1 \
    librdmacm1 \
    rdmacm-utils \
    infiniband-diags \
    perftest \
    # NCCL dependencies
    libnccl2 \
    libnccl-dev \
    # Process accounting
    linux-tools-generic \
    # Misc utilities
    numactl \
    hwloc \
    && rm -rf /var/lib/apt/lists/*

# Create slurmd-specific directories
RUN mkdir -p \
        /var/spool/slurmd \
        /var/log/slurmd \
        /tmp/slurm \
        /dev/shm && \
    chown -R slurm:slurm /var/spool/slurmd /var/log/slurmd /tmp/slurm

# Copy entrypoint and helper scripts
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY gpu-setup.sh /usr/local/bin/gpu-setup.sh
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/gpu-setup.sh

# Copy health check script
COPY <<'EOF' /usr/local/bin/healthcheck.sh
#!/bin/bash
set -e

# Check if slurmd is responding
scontrol ping 2>/dev/null
# Check node state
NODE_STATE=$(sinfo -n $(hostname) -h -o "%t" 2>/dev/null || echo "unknown")
if [[ "$NODE_STATE" == "down"* ]]; then
    exit 1
fi
EOF
RUN chmod +x /usr/local/bin/healthcheck.sh

# slurmd port
EXPOSE 6818

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=120s --retries=3 \
    CMD /usr/local/bin/healthcheck.sh

# Run as root (required for cgroup management and GPU access)
USER root

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["slurmd", "-D", "-vvv"]
