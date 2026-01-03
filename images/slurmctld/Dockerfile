# Slunk Controller Image - slurmctld
# Slurm controller daemon with HA support

ARG BASE_IMAGE=slunk/base:latest
FROM ${BASE_IMAGE}

LABEL component="slurmctld" \
      description="Slurm controller daemon for Slunk"

# Install additional controller dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    mailutils \
    && rm -rf /var/lib/apt/lists/*

# Create slurmctld-specific directories
RUN mkdir -p \
        /var/spool/slurmctld/state \
        /var/spool/slurmctld/checkpoint \
        /var/log/slurmctld && \
    chown -R slurm:slurm /var/spool/slurmctld /var/log/slurmctld

# Copy entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Copy health check script
COPY <<'EOF' /usr/local/bin/healthcheck.sh
#!/bin/bash
set -e

# Check if slurmctld is responding
scontrol ping 2>/dev/null | grep -q "Slurmctld.*UP"
EOF
RUN chmod +x /usr/local/bin/healthcheck.sh

# slurmctld ports
# 6817 - slurmctld
# 6820 - slurmctld backup
EXPOSE 6817 6820

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD /usr/local/bin/healthcheck.sh

# Run as root initially (will drop privileges after setup)
USER root

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["slurmctld", "-D", "-vvv"]
