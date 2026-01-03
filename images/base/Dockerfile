# Slunk Base Image - CUDA-enabled Slurm base
# Supports H100 and B200 GPUs with CUDA 12.x

ARG CUDA_VERSION=12.4.1
ARG UBUNTU_VERSION=22.04
ARG SLURM_VERSION=24.05.3

FROM nvidia/cuda:${CUDA_VERSION}-devel-ubuntu${UBUNTU_VERSION} AS builder

ARG SLURM_VERSION
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive

# Install build dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    curl \
    wget \
    git \
    munge \
    libmunge-dev \
    libmunge2 \
    libhwloc-dev \
    libpam0g-dev \
    liblua5.3-dev \
    libhttp-parser-dev \
    libjson-c-dev \
    libreadline-dev \
    libyaml-dev \
    liblz4-dev \
    libfreeipmi-dev \
    freeipmi \
    librrd-dev \
    libipmimonitoring-dev \
    libmariadb-dev \
    libmariadb-dev-compat \
    libjwt-dev \
    libdbus-1-dev \
    libcurl4-openssl-dev \
    libnuma-dev \
    pkg-config \
    python3 \
    python3-dev \
    bzip2 \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Download and build Slurm
WORKDIR /tmp
RUN curl -fsSL "https://download.schedmd.com/slurm/slurm-${SLURM_VERSION}.tar.bz2" | tar xj && \
    cd slurm-${SLURM_VERSION} && \
    ./configure \
        --prefix=/usr/local \
        --sysconfdir=/etc/slurm \
        --localstatedir=/var \
        --runstatedir=/run \
        --with-munge=/usr \
        --with-jwt=/usr \
        --with-hwloc=/usr \
        --with-http-parser=/usr \
        --with-json=/usr \
        --with-yaml=/usr \
        --with-lz4=/usr \
        --with-freeipmi \
        --with-rrdtool \
        --with-mysql_config=/usr/bin/mariadb_config \
        --with-numa \
        --enable-pam \
        --enable-slurmrestd \
        --enable-x11 && \
    make -j$(nproc) && \
    make install DESTDIR=/slurm-install && \
    cd .. && rm -rf slurm-${SLURM_VERSION}

# Runtime image
FROM nvidia/cuda:${CUDA_VERSION}-runtime-ubuntu${UBUNTU_VERSION}

ARG SLURM_VERSION
LABEL maintainer="slunk" \
      version="${SLURM_VERSION}" \
      description="Slunk base image for Slurm on Kubernetes"

ENV DEBIAN_FRONTEND=noninteractive
ENV SLURM_VERSION=${SLURM_VERSION}

# Install runtime dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    munge \
    libmunge2 \
    libhwloc15 \
    libpam0g \
    liblua5.3-0 \
    libhttp-parser2.9 \
    libjson-c5 \
    libreadline8 \
    libyaml-0-2 \
    liblz4-1 \
    libfreeipmi17 \
    freeipmi-tools \
    librrd8 \
    libipmimonitoring6 \
    libmariadb3 \
    libjwt0 \
    libdbus-1-3 \
    libcurl4 \
    libnuma1 \
    openssh-client \
    openssh-server \
    iputils-ping \
    dnsutils \
    netcat-openbsd \
    curl \
    wget \
    jq \
    vim \
    less \
    procps \
    net-tools \
    iproute2 \
    strace \
    htop \
    ca-certificates \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

# Copy Slurm installation from builder
COPY --from=builder /slurm-install/usr/local /usr/local
COPY --from=builder /slurm-install/etc/slurm /etc/slurm

# Setup directories and permissions
RUN mkdir -p \
        /etc/slurm \
        /var/spool/slurm \
        /var/spool/slurmd \
        /var/spool/slurmctld \
        /var/log/slurm \
        /var/run/slurm \
        /run/munge \
        /etc/munge \
        /var/log/munge \
        /var/lib/munge && \
    groupadd -r -g 1001 slurm && \
    useradd -r -u 1001 -g slurm -d /var/lib/slurm -s /sbin/nologin slurm && \
    groupadd -r -g 1002 munge && \
    useradd -r -u 1002 -g munge -d /var/lib/munge -s /sbin/nologin munge && \
    chown -R slurm:slurm /var/spool/slurm /var/spool/slurmd /var/spool/slurmctld /var/log/slurm /var/run/slurm && \
    chown -R munge:munge /run/munge /etc/munge /var/log/munge /var/lib/munge && \
    chmod 0700 /etc/munge /var/lib/munge

# Update library path
RUN echo "/usr/local/lib" > /etc/ld.so.conf.d/slurm.conf && ldconfig

# Environment for Slurm
ENV PATH="/usr/local/bin:/usr/local/sbin:${PATH}"
ENV LD_LIBRARY_PATH="/usr/local/lib:${LD_LIBRARY_PATH}"

# GPU detection helper
COPY <<'EOF' /usr/local/bin/detect-gpus
#!/bin/bash
# Detect NVIDIA GPUs and output GRES configuration
if command -v nvidia-smi &> /dev/null; then
    GPU_COUNT=$(nvidia-smi -L | wc -l)
    GPU_TYPE=$(nvidia-smi --query-gpu=name --format=csv,noheader | head -1 | tr ' ' '-')
    echo "GPU_COUNT=${GPU_COUNT}"
    echo "GPU_TYPE=${GPU_TYPE}"
    for i in $(seq 0 $((GPU_COUNT - 1))); do
        echo "GPU_${i}_UUID=$(nvidia-smi --query-gpu=uuid --format=csv,noheader | sed -n "$((i+1))p")"
    done
else
    echo "GPU_COUNT=0"
fi
EOF
RUN chmod +x /usr/local/bin/detect-gpus

WORKDIR /
