#!/bin/bash
# Package Center updates can be blocked and allowed again without touching anything else in the package INFO file.
# Run alone with: bash tests/run.sh autoupdate_toggle_changes_only_package_version
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
init_update_fixture

# Arrange: an INFO file with other version-like keys.
info=/var/packages/ContainerManager/INFO
original="$test_tmp_dir/INFO.orig"
cat > "$info" <<'INFO'
package="ContainerManager"
version="24.0.2-1535"
os_min_ver="7.2-63134"
extractsize="123456"
INFO
chmod 640 "$info"
cp "$info" "$original"

# Act/expect: a staged run changes nothing.
(main --stage disable_autoupdate >/dev/null)
expect_files_equal "$original" "$info" 'stage leaves INFO unchanged'

# Act/expect: disabling prefixes the version once, even when run twice.
for run in first second; do
  (main disable_autoupdate >/dev/null)
  expect_eq "$(sed 's/^version="/&9999/' "$original")" "$(<"$info")" "$run disable changes only the version"
done
expect_eq 640 "$(stat -c %a "$info")" 'file permissions are kept'

# Act/expect: enabling restores the original file, even when run twice.
for run in first second; do
  (main enable_autoupdate >/dev/null)
  expect_files_equal "$original" "$info" "$run enable restores INFO"
done
