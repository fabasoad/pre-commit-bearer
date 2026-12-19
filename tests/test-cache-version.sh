#!/usr/bin/env sh

TESTS_DIR=$(dirname "$(realpath "$0")")
ROOT_DIR=$(dirname "${TESTS_DIR}")
SRC_DIR="${ROOT_DIR}/src"

# Creates a temporary consumer directory with stub "curl" and "bearer"
# binaries, so that no download and no real Bearer run are needed. The
# bearer stub reports the version encoded in its file name
# (bearer-<version>). The curl stub records every requested URL in
# ${stub_dir}/curl.log and simulates the download.
prepare_stub() {
  stub_dir=$(mktemp -d)
  mkdir -p "${stub_dir}/bin"
  mkdir -p "${stub_dir}/.fabasoad/pre-commit-bearer/bin"
  cat > "${stub_dir}/tool-stub" <<'EOF'
#!/usr/bin/env sh
version=$(basename "$0" | sed "s/^bearer-//")
for arg in "$@"; do
  if [ "${arg}" = "--version" ] || [ "${arg}" = "version" ]; then
    echo "bearer version ${version},"
    exit 0
  fi
done
exit 0
EOF
  chmod +x "${stub_dir}/tool-stub"
  cat > "${stub_dir}/bin/curl" <<'EOF'
#!/usr/bin/env sh
url=""
for arg in "$@"; do
  case "${arg}" in
    http*) url="${arg}" ;;
  esac
done
echo "${url}" >> "${CURL_LOG}"
case "${url}" in
  *api.github.com*)
    echo '{"tag_name": "v1.52.0"}'
    ;;
  *)
    # Simulate the upstream installer: it installs the binary as
    # "bearer" into the cache bin directory
    mkdir -p "${STUB_CACHE_BIN_DIR}"
    cp "${TOOL_STUB}" "${STUB_CACHE_BIN_DIR}/bearer"
    chmod +x "${STUB_CACHE_BIN_DIR}/bearer"
    echo 'echo "installer args: $@" >> "${CURL_LOG}"'
    ;;
esac
EOF
  chmod +x "${stub_dir}/bin/curl"
}

# Puts a stub bearer binary into the cache under the version-keyed name
seed_cached_tool() {
  version="${1}"
  tool_path="${stub_dir}/.fabasoad/pre-commit-bearer/bin/bearer-${version}"
  cp "${stub_dir}/tool-stub" "${tool_path}"
  chmod +x "${tool_path}"
}

run_hook() {
  output=$(cd "${stub_dir}" && \
    CURL_LOG="${stub_dir}/curl.log" \
    TOOL_STUB="${stub_dir}/tool-stub" \
    STUB_CACHE_BIN_DIR="${stub_dir}/.fabasoad/pre-commit-bearer/bin" \
    PATH="${stub_dir}/bin:${PATH}" "${SRC_DIR}/main.sh" "$@" \
    2>&1 >/dev/null)
  echo "${output}"
}

assert_contains() {
  test_name="${1}"
  haystack="${2}"
  needle="${3}"

  case "${haystack}" in
    *"${needle}"*)
      echo "[PASS] ${test_name}"
      ;;
    *)
      echo "[FAIL] ${test_name}"
      echo "Expected to contain: ${needle}"
      echo "Actual: ${haystack}"
      exit 1
      ;;
  esac
}

assert_not_contains() {
  test_name="${1}"
  haystack="${2}"
  needle="${3}"

  case "${haystack}" in
    *"${needle}"*)
      echo "[FAIL] ${test_name}"
      echo "Expected not to contain: ${needle}"
      echo "Actual: ${haystack}"
      exit 1
      ;;
    *)
      echo "[PASS] ${test_name}"
      ;;
  esac
}

test_stale_cached_tool_is_not_reused() {
  prepare_stub
  seed_cached_tool "1.51.0"
  output=$(run_hook "bearer-secrets" \
    "--hook-args=--bearer-version=1.51.1 --clean-cache=false")
  assert_contains "test_stale_cached_tool_is_not_reused (path): $*" \
    "${output}" \
    "Bearer path: ${stub_dir}/.fabasoad/pre-commit-bearer/bin/bearer-1.51.1"
  assert_contains "test_stale_cached_tool_is_not_reused (download): $*" \
    "$(cat "${stub_dir}/curl.log")" \
    "installer args:"
  rm -rf "${stub_dir}"
}

test_cached_requested_version_is_reused() {
  prepare_stub
  seed_cached_tool "1.51.1"
  output=$(run_hook "bearer-secrets" \
    "--hook-args=--bearer-version=1.51.1 --clean-cache=false")
  assert_contains "test_cached_requested_version_is_reused (path): $*" \
    "${output}" \
    "Bearer path: ${stub_dir}/.fabasoad/pre-commit-bearer/bin/bearer-1.51.1"
  if [ -f "${stub_dir}/curl.log" ]; then
    echo "[FAIL] test_cached_requested_version_is_reused (no download): $*"
    echo "Expected no downloads, actual: $(cat "${stub_dir}/curl.log")"
    exit 1
  fi
  echo "[PASS] test_cached_requested_version_is_reused (no download): $*"
  rm -rf "${stub_dir}"
}

test_latest_resolves_to_cached_version() {
  prepare_stub
  seed_cached_tool "1.52.0"
  output=$(run_hook "bearer-secrets" "--hook-args=--clean-cache=false")
  assert_contains "test_latest_resolves_to_cached_version (path): $*" \
    "${output}" \
    "Bearer path: ${stub_dir}/.fabasoad/pre-commit-bearer/bin/bearer-1.52.0"
  assert_contains "test_latest_resolves_to_cached_version (resolution): $*" \
    "$(cat "${stub_dir}/curl.log")" \
    "api.github.com"
  assert_not_contains "test_latest_resolves_to_cached_version (no download): $*" \
    "$(cat "${stub_dir}/curl.log")" \
    "installer args:"
  rm -rf "${stub_dir}"
}

main() {
  echo "Testing $(basename "$0")..."
  if command -v bearer > /dev/null 2>&1; then
    echo "[SKIP] bearer installed globally"
    return
  fi
  test_stale_cached_tool_is_not_reused
  test_cached_requested_version_is_reused
  test_latest_resolves_to_cached_version
  echo "[PASS] Total 3 tests passed\n"
}

main "$@"
