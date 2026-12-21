#!/bin/bash
# Non-root users can run the plugins in the system Docker CLI plugin folder after an update and after a restore, even
# when DSM left /usr/local/lib/docker readable by root only and the updater ran under umask 077. Run alone with:
# bash tests/run.sh cli_plugins_usable_by_non_root_users
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/update_run_fixture.sh
source "$(dirname "$0")/../lib/update_run_fixture.sh"

# Runs a check as an unprivileged user, the way the Docker CLI of a non-root DSM user looks up plugins.
as_nobody() {
  setpriv --reuid=65534 --regid=65534 --clear-groups "$@"
}
expect_usable_by_nobody() {
  local stage=$1 link
  for link in "$compose_link" "$buildx_link"; do
    expect_success "$stage: non-root user can list ${link%/*}" as_nobody ls "${link%/*}" >/dev/null
    expect_success "$stage: non-root user can run ${link##*/}" as_nobody test -x "$link"
  done
}

# Arrange: a fresh DSM with a root-only /usr/local/lib/docker and DSM's own Compose link, plus a plugin file that
# another tool installed, an older Engine, and a published 27.x archive with the pinned Buildx.
init_update_fixture
prepare_installed_files
prepare_update_run_fixture
plugin_dir_parent="${DOCKER_CLI_PLUGIN_DIR%/*}"
compose_link="$DOCKER_CLI_PLUGIN_DIR/docker-compose"
buildx_link="$DOCKER_CLI_PLUGIN_DIR/docker-buildx"
user_plugin="$DOCKER_CLI_PLUGIN_DIR/docker-userplugin"
rm -rf "$plugin_dir_parent"
mkdir -m 700 "$plugin_dir_parent"
mkdir -m 700 "$DOCKER_CLI_PLUGIN_DIR"
ln -s "$SYNO_DOCKER_BIN/docker-compose" "$compose_link"
printf '#!/bin/sh\n' > "$user_plugin"
chmod 700 "$user_plugin"
mock_installed_versions 26.1.0 2.42.0 1.1.0
make_engine_archive 27.5.1 docker dockerd containerd runc
mock_synopkg started

# Act: update the Engine under a restrictive umask.
update_status=0
update_output=$(
  umask 077
  main --force --skip-iptables --path "$test_tmp_dir" --backup 'plugin-modes.tgz' \
    --docker 27.5.1 --target engine update 2>&1
) || update_status=$?

# Expect: the update succeeds and both plugins work for a non-root user.
expect_eq 0 "$update_status" "update succeeds: $update_output"
expect_usable_by_nobody 'after update'
expect_eq 700 "$(stat -c %a "$user_plugin")" 'a plugin this script did not link keeps its permissions'

# Arrange: an older install left the folders and binaries usable by root only.
chmod 700 "$plugin_dir_parent" "$DOCKER_CLI_PLUGIN_DIR" "$SYNO_DOCKER_BIN"/*
skip_docker_update='false'
skip_compose_update='false'
stage='false'
temp_dir=$(mktemp -d)
backup_dir="$test_tmp_dir"
docker_backup_filename='plugin-modes.tgz'
execute_extract_backup >/dev/null

# Act: restore the binaries from the backup taken by the update.
( umask 077; execute_restore_bin >/dev/null )

# Expect: the restore leaves the plugins usable for a non-root user as well.
expect_usable_by_nobody 'after restore'
cd "$repo_dir"
rm -rf "$temp_dir"
temp_dir=''
printf 'System Docker CLI plugins work for non-root users\n'
