# Disposable Debian test environment; fake DSM paths are created only inside it.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
RUN apt-get update && apt-get install -y --no-install-recommends bash jq && rm -rf /var/lib/apt/lists/* \
    && touch /etc/synology-docker-test-image
WORKDIR /workspace
ENV DSM_MOCK_CONTAINER=1
CMD ["bash", "tests/run.sh"]
