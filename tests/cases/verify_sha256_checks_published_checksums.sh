#!/bin/bash
# Downloads are checked against the checksum their project publishes. Run alone with:
# bash tests/run.sh verify_sha256_checks_published_checksums
# shellcheck source=tests/lib/test_env.sh
source "$(dirname "$0")/../lib/test_env.sh"
init_update_fixture

# Arrange: a downloaded file and the checksum files a mocked upstream serves.
printf 'binary\n' > "$test_tmp_dir/runc.amd64"
good=$(sha256sum "$test_tmp_dir/runc.amd64" | cut -d' ' -f1)
bad=$(printf '0%.0s' {1..64})
curl() {
  local url=''
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      https:*) url=$1; shift ;;
      *) shift ;;
    esac
  done
  case "$url" in
    */bare.sha256) printf '%s\n' "$good" ;;
    */starred.sha256) printf '%s *runc.amd64\n' "${good^^}" ;;
    */multi.sha256sum) printf '%s  runc.arm64\n%s  runc.amd64\n' "$bad" "$good" ;;
    */wrong.sha256sum) printf '%s  runc.amd64\n' "$bad" ;;
    */other.sha256sum) printf '%s  runc.arm64\n' "$good" ;;
    */garbage.sha256) printf '<html>not found</html>\n' ;;
    *) return 22 ;;
  esac
}
file="$test_tmp_dir/runc.amd64"

# Expect: the matching published checksum is accepted in each format upstreams use.
expect_success 'bare hash matches' verify_sha256 "$file" https://example.test/bare.sha256 runc.amd64
expect_success 'binary-mode entry matches, case-insensitively' \
  verify_sha256 "$file" https://example.test/starred.sha256 runc.amd64
expect_success 'entry is picked by name from a multi-file list' \
  verify_sha256 "$file" https://example.test/multi.sha256sum runc.amd64

# Expect: a mismatch, a missing entry, an unusable or unreachable checksum file all abort.
expect_failure 'mismatched checksum aborts' verify_sha256 "$file" https://example.test/wrong.sha256sum runc.amd64
expect_failure 'missing entry aborts' verify_sha256 "$file" https://example.test/other.sha256sum runc.amd64
expect_failure 'non-checksum response aborts' verify_sha256 "$file" https://example.test/garbage.sha256 runc.amd64
expect_failure 'unreachable checksum aborts' verify_sha256 "$file" https://example.test/missing.sha256 runc.amd64
printf 'Checksum verification tests passed\n'
