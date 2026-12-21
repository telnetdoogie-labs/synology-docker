#!/bin/bash
# A Buildx download that fails or does not match its published checksum stops the update before Container Manager
# is stopped. Run alone with: bash tests/run.sh updater_rejects_unverified_buildx
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/update_run_fixture.sh
source "$(dirname "$0")/../lib/update_run_fixture.sh"

# Arrange: a complete Engine archive, with the Buildx release broken in two ways.
init_update_fixture
prepare_installed_files
prepare_update_run_fixture
mock_installed_versions 26.1.0 2.42.0 1.1.0
make_engine_archive 27.5.1 docker dockerd containerd runc
installed_before=$(installed_file_hashes)
buildx_asset=${PINNED_BUILDX##*/}
variants=(
  "mismatch|Checksum mismatch for $buildx_asset"
  "missing|Docker Buildx binary could not be downloaded"
)
for variant in "${variants[@]}"; do
  IFS='|' read -r broken expected_error <<< "$variant"
  publish_buildx "$(printf 'f%.0s' {1..64})"
  [[ "$broken" = missing ]] && rm -f "$mock_downloads/$buildx_asset"
  mock_synopkg started

  # Act: update the Engine through the real entrypoint.
  update_status=0
  update_output=$(
    main --force --skip-iptables --path "$test_tmp_dir" --backup "buildx-$broken.tgz" \
      --docker 27.5.1 --target engine update 2>&1
  ) || update_status=$?

  # Expect: the update stops with the cause, Docker keeps running, and nothing is installed or linked.
  expect_eq 1 "$update_status" "Buildx $broken fails the update"
  expect_contains "$update_output" "$expected_error" "Buildx $broken names the cause"
  expect_file_lacks "$synopkg_log" stop "Buildx $broken does not stop Container Manager"
  expect_eq started "$(<"$synopkg_state")" "Buildx $broken leaves Container Manager running"
  expect_eq "$installed_before" "$(installed_file_hashes)" "Buildx $broken leaves installed files unchanged"
  expect_file_absent "$SYNO_DOCKER_BIN/docker-buildx" "Buildx $broken installs no Buildx"
  expect_file_absent "$DOCKER_CLI_PLUGIN_DIR/docker-buildx" "Buildx $broken links no plugin"
done
printf 'Unverified Buildx downloads stop the update before Docker is touched\n'
