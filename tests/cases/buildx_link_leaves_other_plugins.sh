#!/bin/bash
# The Buildx link is created only where no 'docker-buildx' plugin exists; one the user or another tool put there is
# left alone. Run alone with: bash tests/run.sh buildx_link_leaves_other_plugins
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
init_update_fixture
prepare_installed_files
printf '#!/bin/sh\n# installed buildx\n' > "$SYNO_DOCKER_BIN/docker-buildx"
buildx_link="$DOCKER_CLI_PLUGIN_DIR/docker-buildx"

# Arrange/act/expect: with no plugin folder, the folder and link are created.
link_output=$(link_buildx_plugin)
expect_eq "$SYNO_DOCKER_BIN/docker-buildx" "$(readlink "$buildx_link")" 'missing plugin is linked'
expect_contains "$link_output" "Linked Docker Buildx into $DOCKER_CLI_PLUGIN_DIR" 'new link is reported'

# Arrange/act/expect: a regular plugin file someone else installed is kept.
rm -f "$buildx_link"
printf '#!/bin/sh\n# user buildx\n' > "$buildx_link"
cp "$buildx_link" "$test_tmp_dir/user-buildx"
link_output=$(link_buildx_plugin)
expect_files_equal "$test_tmp_dir/user-buildx" "$buildx_link" 'existing plugin file is not replaced'
expect_contains "$link_output" "Leaving the existing Docker CLI plugin $buildx_link in place" 'kept plugin is reported'

# Arrange/act/expect: a link to another Buildx, even a broken one, is kept.
for other_target in /opt/buildx/docker-buildx "$test_tmp_dir/missing-buildx"; do
  rm -f "$buildx_link"
  ln -s "$other_target" "$buildx_link"
  link_output=$(link_buildx_plugin)
  expect_eq "$other_target" "$(readlink "$buildx_link")" "link to $other_target is not replaced"
  expect_contains "$link_output" 'Leaving the existing Docker CLI plugin' "kept link to $other_target is reported"
done
printf 'Buildx link leaves other plugins in place\n'
