# Slunk Database Daemon Image - slurmdbd
# Slurm accounting database daemon

ARG BASE_IMAGE=slunk/base:latest
FROM ${BASE_IMAGE}

LABEL component="slurmdbd" \
      description="Slurm database daemon for Slunk"

# Install database client
RUN apt-get update && apt-get install -y --no-install-recommends \
    mariadb-client \
    && rm -rf /var/lib/apt/lists/*

# Create slurmdbd-specific directories
RUN mkdir -p \
        /var/spool/slurmdbd \
        /var/log/slurmdbd \
        /var/run/slurmdbd && \
    chown -R slurm:slurm /var/spool/slurmdbd /var/log/slurmdbd /var/run/slurmdbd

# Copy entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Copy health check script
COPY <<'EOF' /usr/local/bin/healthcheck.sh
#!/bin/bash
set -e

# Check if slurmdbd is responding
sacctmgr show cluster -P 2>/dev/null | head -1
EOF
RUN chmod +x /usr/local/bin/healthcheck.sh

# slurmdbd port
EXPOSE 6819

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD /usr/local/bin/healthcheck.sh

USER root

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["slurmdbd", "-D", "-vvv"]
