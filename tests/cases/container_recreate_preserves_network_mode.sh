#!/bin/bash
# The recreate hint keeps a container's network mode, such as --network host.
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/container_fixture.sh
source "$(dirname "$0")/../lib/container_fixture.sh"

with_network_mode() {
  DOCKER_FIXTURE=$(jq -c --arg mode "$1" '.[0].HostConfig.NetworkMode = $mode' <<< "$DOCKER_FIXTURE")
  export DOCKER_FIXTURE
  suggestion=$("$repo_dir/container_recreate.sh" review-test)
  run_result=$(eval "$suggestion")
}

# Arrange: the shared container uses a user-defined network.
# Act: render the suggestion and replay it against fake Docker.
with_network_mode 'custom-net'
# Expect: the network is passed as its own argument.
expect_contains "$suggestion" '--network custom-net' 'retains user-defined network'
expect_contains "$run_result" $'<--network>\n<custom-net>' 'passes user-defined network'

# Arrange/Act: a host-network container, the case reported for an iperf3 container.
with_network_mode 'host'
# Expect: host networking is kept.
expect_contains "$suggestion" '--network host' 'retains host network'
expect_contains "$run_result" $'<--network>\n<host>' 'passes host network'

# Arrange/Act: Docker's default bridge network.
with_network_mode 'bridge'
# Expect: no flag is added for the default.
expect_not_contains "$suggestion" '--network' 'omits flag for default bridge'
