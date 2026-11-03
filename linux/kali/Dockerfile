FROM kalilinux/kali-rolling:latest

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    bash \
    ca-certificates \
    coreutils \
    curl \
    dnsutils \
    dnsrecon \
    git \
    iproute2 \
    iputils-ping \
    jq \
    less \
    lsof \
    lynis \
    net-tools \
    netcat-traditional \
    nikto \
    nmap \
    openssl \
    procps \
    psmisc \
    python3 \
    python3-pip \
    rkhunter \
    rsync \
    socat \
    sudo \
    tcpdump \
    tshark \
    wget \
    whatweb \
    whois \
    yara \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m -s /bin/bash operator \
    && mkdir -p /etc/sudoers.d \
    && printf 'operator ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/operator \
    && chmod 0440 /etc/sudoers.d/operator

WORKDIR /workspace

COPY linux /opt/superpower-shell/linux

ENV SUPERPOWER_SHELL_LINUX_ROOT=/opt/superpower-shell/linux

CMD ["/bin/bash"]
