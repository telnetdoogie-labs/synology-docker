#!/bin/bash
# Bind mounts with spaces stay one argv item and retain read-only mode. Volumes are mounted by name, so Docker still
# sees them as used and pruning volumes cannot delete them.
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/container_fixture.sh
source "$(dirname "$0")/../lib/container_fixture.sh"
# shellcheck source=tests/lib/recreate_hint_fixture.sh
source "$(dirname "$0")/../lib/recreate_hint_fixture.sh"

# Arrange: inspected container has a read-only bind and a writable named volume.
# Act: render the suggestion and replay it against fake Docker.
render_recreate_hint
printf -v quoted_volume '%q' "$malicious_source:/data path:ro"

# Expect: quoting protects the spaced path without losing :ro or volume identity.
expect_contains "$suggestion" "-v $quoted_volume" 'quotes the read-only bind mount'
expect_contains "$suggestion" '-v config_volume:/config' 'mounts the named volume by name'
expect_not_contains "$suggestion" '/var/lib/docker/volumes' 'does not mount the path of the volume data'
expect_contains "$run_result" "<$malicious_source:/data path:ro>" 'passes read-only bind as one argument'
expect_contains "$run_result" '<config_volume:/config>' 'passes named volume'
expect_file_absent "$test_tmp_dir/should-not-run-mount" 'bind path did not execute'

# Arrange: tmpfs mounts, as Docker reports them for '--tmpfs' and for '--mount type=tmpfs'.
DOCKER_FIXTURE=$(jq -c '.[0].HostConfig.Tmpfs = {"/scratch": "size=1m", "/run": ""}
  | .[0].HostConfig.Mounts = [{Type: "tmpfs", Target: "/cache", TmpfsOptions: {SizeBytes: 2097152}}]
  | .[0].Mounts += [{Type: "tmpfs", Source: "", Destination: "/cache", RW: true}]' <<< "$DOCKER_FIXTURE")

# Act: render and replay the suggestion again.
render_recreate_hint

# Expect: each becomes a tmpfs flag, not a volume without a source.
expect_contains "$run_result" $'<--tmpfs>\n</scratch:size=1m>' 'passes a tmpfs mount with its options'
expect_contains "$run_result" $'<--tmpfs>\n</run>' 'passes a tmpfs mount without options'
expect_contains "$run_result" $'<--tmpfs>\n</cache:size=2097152>' 'passes a tmpfs mount made with --mount'
expect_not_contains "$run_result" '<:/cache>' 'does not add a volume without a source'
