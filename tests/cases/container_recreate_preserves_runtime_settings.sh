#!/bin/bash
# The recreate hint keeps the restart policy, privileges, devices, and entrypoint, and names settings it leaves out.
# Run alone with: bash tests/run.sh container_recreate_preserves_runtime_settings
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/container_fixture.sh
source "$(dirname "$0")/../lib/container_fixture.sh"
# shellcheck source=tests/lib/recreate_hint_fixture.sh
source "$(dirname "$0")/../lib/recreate_hint_fixture.sh"

with_settings() {
  DOCKER_FIXTURE=$(jq -c "$1" <<< "$DOCKER_FIXTURE")
  render_recreate_hint
}

# Act/expect: the shared container's restart policy and two-part entrypoint are kept, and nothing else is claimed.
render_recreate_hint
expect_contains "$run_result" $'<--restart>\n<unless-stopped>' 'keeps the restart policy'
expect_contains "$run_result" $'<--entrypoint>\n</entry>' 'keeps the entrypoint program'
expect_contains "$run_result" $'<example/test:1>\n<--entry-flag>\n<argument with spaces>' \
  'puts the rest of the entrypoint before the command'
expect_not_contains "$run_result" '<--privileged>' 'does not add privileges'
expect_not_contains "$suggestion" '#' 'adds no note when nothing is left out'

# Act/expect: privileges, devices, and a restart limit are kept.
with_settings '.[0].HostConfig += {Privileged: true, CapAdd: ["NET_ADMIN"], CapDrop: ["MKNOD"],
  RestartPolicy: {Name: "on-failure", MaximumRetryCount: 3},
  Devices: [{PathOnHost: "/dev/dri", PathInContainer: "/dev/dri", CgroupPermissions: "rwm"}]}'
expect_contains "$run_result" '<--privileged>' 'keeps privileged mode'
expect_contains "$run_result" $'<--cap-add>\n<NET_ADMIN>' 'keeps an added capability'
expect_contains "$run_result" $'<--cap-drop>\n<MKNOD>' 'keeps a dropped capability'
expect_contains "$run_result" $'<--device>\n</dev/dri:/dev/dri:rwm>' 'keeps a device'
expect_contains "$run_result" $'<--restart>\n<on-failure:3>' 'keeps the restart limit'

# Act/expect: settings the command leaves out are named, and the suggestion can still be pasted.
with_settings '.[0].Config.User = "1000" | .[0].HostConfig.Memory = 1048576
  | .[0].HostConfig.RestartPolicy = {Name: "no", MaximumRetryCount: 0}'
expect_contains "$suggestion" 'not in the command above: --user, --memory' 'names the settings it leaves out'
expect_contains "$suggestion" 'docker inspect review-test' 'says how to check them'
expect_not_contains "$suggestion" '--restart' 'adds no flag for the default restart policy'
expect_contains "$run_result" 'MOCK_DOCKER_RUN' 'a suggestion with a note still runs'
