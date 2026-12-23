#!/bin/bash
# When the fuse-overlayfs installer finds overlay support and changes nothing, the updater still refuses to put
# Docker 24+ on an aufs daemon, before Docker is stopped.
# Run alone with: bash tests/run.sh fuse_overlayfs_no_op_still_blocks_aufs
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"

# Arrange: a copy of the scripts whose fuse-overlayfs installer sets $new_driver, or changes nothing if it's empty.
work_repo="$test_tmp_dir/repo"
mkdir -p "$work_repo"
cp -a "$repo_dir"/. "$work_repo"
rm -rf "$work_repo/.git"
cat > "$work_repo/install_fuse_overlayfs.sh" <<'STUB'
#!/bin/bash
json=/var/packages/ContainerManager/etc/dockerd.json
[ -n "$new_driver" ] || { echo "Nothing to do."; exit 0; }
jq --arg driver "$new_driver" '.["storage-driver"] = $driver' "$json" > "$json.tmp" && mv "$json.tmp" "$json"
STUB
chmod +x "$work_repo/install_fuse_overlayfs.sh"
repo_dir=$work_repo
init_update_fixture

run_setup() {
  export new_driver=$1
  target_docker_version=$2
  force=$3
  jq '.["storage-driver"] = "aufs"' "$repo_dir/test_file/dockerd.json" > "$SYNO_DOCKER_JSON"
  install_fuse='true'
  stage='false'
  skip_docker_update='false'
  total_steps=10
  define_storage_driver
  expect_eq 11 "$total_steps" 'the fuse-overlayfs step is counted once'
  setup_fuse_overlayfs
  expect_eq 11 "$total_steps" 'repeating the check adds no step'
}

# Act/expect: the installer changed nothing, so Docker 29 on aufs is refused with advice.
status=0
output=$(run_setup '' 29.0.0 false 2>&1) || status=$?
expect_eq 1 "$status" 'an unchanged aufs driver stops the update'
expect_contains "$output" "can't use the 'aufs' storage driver" 'the failure names the storage driver'

# Act/expect: --force still warns and continues.
output=$(run_setup '' 29.0.0 true 2>&1)
expect_contains "$output" 'continuing because of --force' '--force keeps its existing meaning'

# Act/expect: a completed switch, and an Engine that still supports aufs, both continue.
output=$(run_setup fuse-overlayfs 29.0.0 false 2>&1)
expect_not_contains "$output" 'aufs' 'a completed switch passes the check'
output=$(run_setup '' 23.0.6 false 2>&1)
expect_not_contains "$output" "can't use" 'an Engine with aufs support passes the check'
