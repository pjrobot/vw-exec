# The lines to add to the image Hermes runs terminal commands in (the
# `terminal.docker_image` in config.yaml). Not a complete Dockerfile: put them
# in your own, after the base image and curl/unzip are available.

# Bitwarden CLI. The release zip holds one self-contained binary. Pin the
# version and the zip's sha256 from https://github.com/bitwarden/clients/releases
# (tags cli-v*), so a rebuild can't silently pick up a different bw.
ARG BW_VERSION=2026.11.0
ARG BW_SHA256=<sha256 of bw-bit-linux-${BW_VERSION}.zip>
RUN set -eux; \
    curl -fsSLo /tmp/bw.zip \
      "https://github.com/bitwarden/clients/releases/download/cli-v${BW_VERSION}/bw-bit-linux-${BW_VERSION}.zip"; \
    echo "${BW_SHA256}  /tmp/bw.zip" | sha256sum -c -; \
    unzip -q /tmp/bw.zip bw -d /usr/local/bin; \
    chmod 0755 /usr/local/bin/bw; \
    rm -f /tmp/bw.zip

# vw-exec, vendored next to the Dockerfile. Pin it to a commit you have read.
COPY vw-exec /usr/local/bin/vw-exec
RUN chmod 0755 /usr/local/bin/vw-exec

# Fail the build, not the agent's first tool call, if either is broken.
RUN BITWARDENCLI_APPDATA_DIR=/tmp/bw-smoke bw --version && rm -rf /tmp/bw-smoke && \
    vw-exec --help >/dev/null
