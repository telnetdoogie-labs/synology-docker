#!/bin/bash
# The recreate hint leaves out what the container only inherits from its image, and nothing else. In particular, a
# variable is kept even when the shell running the hint has one with the same name.
# Run alone with: bash tests/run.sh container_recreate_leaves_out_image_defaults
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/container_fixture.sh
source "$(dirname "$0")/../lib/container_fixture.sh"
# shellcheck source=tests/lib/recreate_hint_fixture.sh
source "$(dirname "$0")/../lib/recreate_hint_fixture.sh"

# Arrange: the image sets a variable, an entrypoint, a user, and a label. The container changes only TZ, which this
# shell has too.
export TZ='Europe/London'
export IMAGE_FIXTURE='[{"Config":{"Env":["PATH=/image/bin","TZ=UTC"],"Entrypoint":["/entry","--entry-flag"],"User":"app","Labels":{"from":"image"}}}]'
DOCKER_FIXTURE=$(jq -c '.[0].Config += {Env: ["PATH=/image/bin", "TZ=America/New_York"], User: "app",
  Labels: {from: "image"}}' <<< "$DOCKER_FIXTURE")

# Act: render the suggestion and replay it against fake Docker.
render_recreate_hint

# Expect: only the container's own value is shown.
expect_contains "$run_result" '<TZ=America/New_York>' 'keeps a variable this shell also has'
expect_not_contains "$suggestion" 'PATH=' 'leaves out a variable from the image'
expect_not_contains "$suggestion" '--entrypoint' 'leaves out the entrypoint from the image'
expect_not_contains "$run_result" '<--entry-flag>' 'does not repeat the image entrypoint as a command'
expect_contains "$run_result" $'<example/test:1>\n<argument with spaces>' 'keeps the command'
expect_not_contains "$suggestion" '#' 'does not list inherited settings as left out'

# Act/expect: when the image is gone, everything is shown.
unset IMAGE_FIXTURE
render_recreate_hint
expect_contains "$run_result" '<PATH=/image/bin>' 'shows every variable without the image'
expect_contains "$run_result" $'<--entrypoint>\n</entry>' 'shows the entrypoint without the image'
