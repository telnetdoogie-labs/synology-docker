#!/bin/bash
# A Docker 29+ update or offline install stops before the backup, any download, or stopping Docker when the AppArmor
# profile can't be installed. Run alone with: bash tests/run.sh update_checks_apparmor_before_downloading
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"

# Arrange: a copy of the scripts whose AppArmor installer reports a problem and logs its arguments.
work_repo="$test_tmp_dir/repo"
mkdir -p "$work_repo" "$test_tmp_dir/offline"
cp -a "$repo_dir"/. "$work_repo"
rm -rf "$work_repo/.git"
apparmor_log="$test_tmp_dir/apparmor.log"
cat > "$work_repo/install_apparmor_profile.sh" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >> "$apparmor_log"
echo "ERROR: Cannot safely replace the AppArmor parser" >&2
exit 1
STUB
repo_dir=$work_repo
init_update_fixture
prepare_installed_files
mkdir -p /etc.defaults
printf 'majorversion="7"\nproductversion="7.2"\n' > /etc.defaults/VERSION
service_log="$test_tmp_dir/service.log"
printf '#!/bin/sh\necho "$1" >> "%s"\necho started\n' "$service_log" > /usr/syno/bin/synopkg
chmod +x /usr/syno/bin/synopkg
curl_log="$test_tmp_dir/curl.log"
touch "$test_tmp_dir/offline/docker-29.0.0.tgz" "$test_tmp_dir/offline/docker-compose"
cp "$SYNO_DOCKER_JSON" "$test_tmp_dir/dockerd.json.orig"
cp "$SYNO_DOCKER_SCRIPT" "$test_tmp_dir/start-stop-status.orig"

run_updater() {
  docker() {
    case "$1" in
      ps) return 0 ;;
      -v) printf 'Docker version 27.5.1, build test\n' ;;
      *) return 1 ;;
    esac
  }
  docker-compose() { printf 'Docker Compose version v2.1.1\n'; }
  containerd() { printf 'containerd containerd.io v1.7.0\n'; }
  runc() { printf 'runc version 1.1.0\n'; }
  curl() { printf '%s\n' "$*" >> "$curl_log"; return 22; }
  main --force --skip-iptables --path "$test_tmp_dir" --backup apparmor-check.tgz "$@" 2>&1
}

expect_stopped_early() {
  local name=$1 status=0 output
  shift
  : > "$apparmor_log"
  : > "$curl_log"
  : > "$service_log"
  # Act.
  output=$(run_updater "$@") || status=$?

  # Expect: the read-only check ran and stopped the run before anything was touched.
  expect_eq 1 "$status" "$name fails when the profile can't be installed"
  expect_eq '--check' "$(<"$apparmor_log")" "$name only asks the AppArmor installer to check"
  expect_contains "$output" 'Cannot safely replace the AppArmor parser' "$name shows the reason"
  expect_contains "$output" 'Nothing was downloaded or changed' "$name says nothing changed"
  expect_not_contains "$output" 'Step 1 from' "$name starts no step"
  expect_eq '' "$(<"$curl_log")" "$name downloads nothing"
  expect_file_lacks "$service_log" stop "$name leaves Docker running"
  expect_file_absent "$test_tmp_dir/apparmor-check.tgz" "$name takes no backup"
  expect_files_equal "$test_tmp_dir/dockerd.json.orig" "$SYNO_DOCKER_JSON" "$name leaves the daemon config unchanged"
  expect_files_equal "$test_tmp_dir/start-stop-status.orig" "$SYNO_DOCKER_SCRIPT" "$name leaves the startup script unchanged"
}

expect_stopped_early update --docker 29.0.0 --compose 2.42.0 update
expect_stopped_early install install "$test_tmp_dir/offline"

# Expect: the check is skipped when the profile isn't needed or the run is staged.
: > "$apparmor_log"
install_apparmor='false' stage='false' validate_apparmor_profile
install_apparmor='true' stage='true' validate_apparmor_profile
expect_eq '' "$(<"$apparmor_log")" 'check is skipped when the profile is not needed or the run is staged'
