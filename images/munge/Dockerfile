# Slunk Munge Image
# Munge authentication daemon

FROM ubuntu:22.04

LABEL component="munge" \
      description="Munge authentication daemon for Slunk"

ENV DEBIAN_FRONTEND=noninteractive

# Install munge
RUN apt-get update && apt-get install -y --no-install-recommends \
    munge \
    libmunge2 \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Setup directories
RUN mkdir -p \
        /run/munge \
        /etc/munge \
        /var/log/munge \
        /var/lib/munge && \
    groupadd -r -g 1002 munge && \
    useradd -r -u 1002 -g munge -d /var/lib/munge -s /sbin/nologin munge && \
    chown -R munge:munge /run/munge /etc/munge /var/log/munge /var/lib/munge && \
    chmod 0700 /etc/munge /var/lib/munge

# Copy entrypoint
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Health check
COPY <<'EOF' /usr/local/bin/healthcheck.sh
#!/bin/bash
munge -n 2>/dev/null | unmunge 2>/dev/null
EOF
RUN chmod +x /usr/local/bin/healthcheck.sh

HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD /usr/local/bin/healthcheck.sh

USER root

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["munged", "--foreground"]
