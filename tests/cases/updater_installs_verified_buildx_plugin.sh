#!/bin/bash
# An Engine update installs the pinned, checksum-verified Buildx with the Engine binaries and links it into the Docker
# CLI plugin folder; a second update keeps the link. Run alone with:
# bash tests/run.sh updater_installs_verified_buildx_plugin
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/update_run_fixture.sh
source "$(dirname "$0")/../lib/update_run_fixture.sh"

# Arrange: an older Engine is installed and a complete 27.x archive (no kernel modules or AppArmor) is published,
# along with the pinned Buildx release.
init_update_fixture
prepare_installed_files
prepare_update_run_fixture
mock_installed_versions 26.1.0 2.42.0 1.1.0
make_engine_archive 27.5.1 docker dockerd containerd runc
mock_synopkg started
buildx_link="$DOCKER_CLI_PLUGIN_DIR/docker-buildx"

for run in first second; do
  : > "$curl_log"

  # Act: update the Engine through the real entrypoint.
  update_status=0
  update_output=$(
    main --force --skip-iptables --path "$test_tmp_dir" --backup "buildx-$run.tgz" \
      --docker 27.5.1 --target engine update 2>&1
  ) || update_status=$?

  # Expect: the pinned Buildx is downloaded, verified, installed, and linked.
  expect_eq 0 "$update_status" "$run update succeeds"
  expect_contains "$(<"$curl_log")" "$PINNED_BUILDX" "$run update downloads the pinned Buildx"
  expect_contains "$(<"$curl_log")" "$PINNED_BUILDX_SUMS" "$run update fetches the published Buildx checksums"
  expect_contains "$update_output" "Verified SHA-256 checksum of ${PINNED_BUILDX##*/}" "$run update verifies Buildx"
  expect_files_equal "$mock_downloads/${PINNED_BUILDX##*/}" "$SYNO_DOCKER_BIN/docker-buildx" \
    "$run update installs Buildx with the Engine binaries"
  expect_success "$run update leaves Buildx executable" test -x "$SYNO_DOCKER_BIN/docker-buildx"
  expect_success "$run update leaves a plugin link" test -L "$buildx_link"
  expect_eq "$SYNO_DOCKER_BIN/docker-buildx" "$(readlink "$buildx_link")" "$run update links the installed Buildx"
  expect_eq started "$(<"$synopkg_state")" "$run update restarts Container Manager"
done

# Expect: only the first run creates the link; the second finds it in place.
expect_file_exists "$test_tmp_dir/buildx-second.tgz" 'second update ran to completion'
expect_not_contains "$update_output" 'Linked Docker Buildx' 'second update keeps the existing link'
expect_not_contains "$update_output" 'Leaving the existing Docker CLI plugin' 'second update recognizes its own link'
printf 'Engine updates install and link the verified Buildx plugin\n'
