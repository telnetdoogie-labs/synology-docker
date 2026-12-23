#!/bin/bash
# An INFO file the updater doesn't understand is never edited.
# Run alone with: bash tests/run.sh autoupdate_rejects_unreadable_package_version
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
init_update_fixture
info=/var/packages/ContainerManager/INFO

# Act/expect: a missing INFO file is an error.
expect_failure 'missing INFO is rejected' main disable_autoupdate

# Act/expect: missing, unexpected, and duplicate versions are rejected and left alone.
for content in 'package="ContainerManager"' 'version="beta"' $'version="24.0.2-1535"\nversion="24.0.2-1536"'; do
  printf '%s\n' "$content" > "$info"
  expect_failure 'unexpected version is rejected' main disable_autoupdate
  expect_eq "$content" "$(<"$info")" 'rejected INFO is unchanged'
done
expect_eq INFO "$(cd "${info%/*}" && echo INFO*)" 'no temporary files are left behind'
