#!/bin/bash
# 'download PATH' saves the verified Buildx next to the Engine archive and 'install PATH' installs it; a download
# folder made before Buildx was added still installs, without Buildx. Run alone with:
# bash tests/run.sh offline_install_uses_downloaded_buildx
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/update_run_fixture.sh
source "$(dirname "$0")/../lib/update_run_fixture.sh"

# Arrange: an older Engine is installed and a complete 27.x archive is published.
init_update_fixture
prepare_installed_files
prepare_update_run_fixture
mock_installed_versions 26.1.0 2.42.0 1.1.0
make_engine_archive 27.5.1 docker dockerd containerd runc
offline_dir="$test_tmp_dir/offline"
mkdir -p "$offline_dir"

# Act: download the Engine for offline use.
download_status=0
download_output=$(main --force --docker 27.5.1 --target engine download "$offline_dir" 2>&1) || download_status=$?

# Expect: the archive and the verified Buildx are saved together.
expect_eq 0 "$download_status" 'download succeeds'
expect_file_exists "$offline_dir/docker-27.5.1.tgz" 'download saves the Engine archive'
expect_files_equal "$mock_downloads/${PINNED_BUILDX##*/}" "$offline_dir/docker-buildx" 'download saves Buildx'
expect_contains "$download_output" "Verified SHA-256 checksum of ${PINNED_BUILDX##*/}" 'download verifies Buildx'

# Act: install from that folder.
mock_synopkg started
install_status=0
install_output=$(
  main --force --skip-iptables --path "$test_tmp_dir" --backup offline-buildx.tgz --target engine \
    install "$offline_dir" 2>&1
) || install_status=$?

# Expect: Buildx is installed and linked with the Engine.
expect_eq 0 "$install_status" 'install with Buildx succeeds'
expect_files_equal "$offline_dir/docker-buildx" "$SYNO_DOCKER_BIN/docker-buildx" 'install copies the downloaded Buildx'
expect_eq "$SYNO_DOCKER_BIN/docker-buildx" "$(readlink "$DOCKER_CLI_PLUGIN_DIR/docker-buildx")" 'install links Buildx'
expect_file_exists "$offline_dir/docker-buildx" 'install keeps the offline Buildx'

# Arrange: a download folder made before Buildx was added, on a NAS without Buildx.
rm -f "$offline_dir/docker-buildx" "$SYNO_DOCKER_BIN/docker-buildx" "$DOCKER_CLI_PLUGIN_DIR/docker-buildx"
mock_synopkg started

# Act: install from it.
install_status=0
install_output=$(
  main --force --skip-iptables --path "$test_tmp_dir" --backup offline-no-buildx.tgz --target engine \
    install "$offline_dir" 2>&1
) || install_status=$?

# Expect: the Engine is installed, the missing Buildx is reported, and nothing is linked.
expect_eq 0 "$install_status" 'install without Buildx succeeds'
expect_file_contains "$SYNO_DOCKER_BIN/docker" '# new docker' 'install without Buildx installs the Engine'
expect_contains "$install_output" "No Docker Buildx binary in $offline_dir" 'install without Buildx says so'
expect_file_absent "$SYNO_DOCKER_BIN/docker-buildx" 'install without Buildx installs no Buildx'
expect_file_absent "$DOCKER_CLI_PLUGIN_DIR/docker-buildx" 'install without Buildx links no plugin'
printf 'Offline installs use a downloaded Buildx and still work without one\n'
