# Disposable Debian test environment; fake DSM paths are created only inside it.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
RUN apt-get update && apt-get install -y --no-install-recommends bash jq && rm -rf /var/lib/apt/lists/* \
    && touch /etc/synology-docker-test-image
WORKDIR /workspace
ENV DSM_MOCK_CONTAINER=1
CMD ["bash", "tests/run.sh"]
