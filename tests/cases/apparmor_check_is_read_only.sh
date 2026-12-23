#!/bin/bash
# The pre-flight check (install_apparmor_profile.sh --check) finds every known blocker and never changes a file.
# Run alone with: bash tests/run.sh apparmor_check_is_read_only
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
# shellcheck source=tests/lib/apparmor_fixture.sh
source "$(dirname "$0")/../lib/apparmor_fixture.sh"

file_state() {
  find "$test_tmp_dir" /var/packages/ContainerManager -type f -exec sha256sum {} + | sort -k 2
}

# Arguments: expected status, expected output, description.
expect_check() {
  local before output status=0
  before=$(file_state)
  output=$(bash "$apparmor_script" --check 2>&1) || status=$?
  expect_eq "$1" "$status" "$3"
  expect_contains "$output" "$2" "$3"
  expect_eq "$before" "$(file_state)" "$3: no file changes"
}

# Each setup runs in a subshell, because the fixture's constants can only be set once per shell.
# Act/expect: a new setup and one this project already manages both pass.
(
  prepare_apparmor_fixture
  expect_check 0 'can be installed' 'a new setup passes'
  install_managed_apparmor
  expect_check 0 'can be installed' 'an existing managed setup passes'

  # Act/expect: a managed wrapper without the original parser behind it is found.
  rm -f "${parser}.real"
  expect_check 1 'Original AppArmor parser is missing' 'a missing original parser fails'
)

# Act/expect: a leftover parser backup is found.
(
  prepare_apparmor_fixture
  cp /bin/true "${parser}.real"
  expect_check 1 'Cannot safely replace the AppArmor parser' 'a leftover parser backup fails'
)
rm -f "$test_tmp_dir/apparmor_parser.real"

# Act/expect: someone else's parser script is found.
(
  prepare_apparmor_fixture
  printf '#!/bin/sh\n' > "$parser"
  expect_check 1 'unmanaged AppArmor parser script' 'an unmanaged parser script fails'
)

# Act/expect: someone else's profile is found.
(
  prepare_apparmor_fixture
  printf 'unmanaged profile\n' > "$profile"
  expect_check 1 'Existing unmanaged AppArmor profile' 'an unmanaged profile fails'
)

# Act/expect: a startup script without the expected line is found.
(
  prepare_apparmor_fixture
  printf '#!/bin/sh\n' > "$SYNO_DOCKER_SCRIPT"
  expect_check 1 'anchor not found' 'a missing startup anchor fails'
)

# Act/expect: AppArmor being off is not a problem.
(
  prepare_apparmor_fixture
  printf 'N\n' > "$enabled"
  printf '#!/bin/sh\n' > "$parser"
  expect_check 0 'not enabled' 'disabled AppArmor passes'
)
