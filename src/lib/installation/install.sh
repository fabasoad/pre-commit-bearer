#!/usr/bin/env sh

_fetch_latest_version() {
  curl -s "https://api.github.com/repos/${_UPSTREAM_FULL_REPO_NAME}/releases/latest" \
    | grep '"tag_name":' \
    | sed -E 's/.*"([^"]+)".*/\1/' \
    | sed 's/v//'
}

install() {
  fabasoad_log "debug" "Verifying Bearer installation"
  if command -v bearer &> /dev/null; then
    bearer_path="$(which bearer)"
    fabasoad_log "debug" "Bearer is found at ${bearer_path}. Installation skipped"
  else
    if [ -f "${CONFIG_CACHE_APP_BIN_DIR}" ]; then
      err_msg="${CONFIG_CACHE_APP_BIN_DIR} existing file prevents from creating"
      err_msg="${err_msg} a cache directory with the same name. Please either"
      err_msg="${err_msg} remove this file or install bearer globally manually."
      fabasoad_log "error" "${err_msg}"
      exit 1
    fi
    version="${PRE_COMMIT_BEARER_BEARER_VERSION}"
    if [ "${version}" = "latest" ]; then
      version="$(_fetch_latest_version)"
    fi
    if [ -z "${version}" ]; then
      fabasoad_log "error" "Failed to fetch the latest Bearer version."
      exit 1
    fi
    # Cache file name is keyed by version, so that a binary cached for one
    # Bearer version is never reused when another version is requested
    bearer_path="${CONFIG_CACHE_APP_BIN_DIR}/bearer-${version}"
    mkdir -p "${CONFIG_CACHE_APP_BIN_DIR}"
    if [ -f "${bearer_path}" ]; then
      fabasoad_log "debug" "Bearer is found at ${bearer_path}. Installation skipped"
    else
      fabasoad_log "debug" "Bearer is not found. Downloading ${version} version:"
      # The installer always installs the binary as "bearer", so remove any
      # stale copy first and rename the installed binary to the
      # version-keyed cache path afterwards
      rm -f "${CONFIG_CACHE_APP_BIN_DIR}/bearer"
      curl -sfL "https://raw.githubusercontent.com/${_UPSTREAM_FULL_REPO_NAME}/main/contrib/install.sh" | sh -s -- -b "${CONFIG_CACHE_APP_BIN_DIR}" "v${version}" >&2
      if [ ! -f "${CONFIG_CACHE_APP_BIN_DIR}/bearer" ]; then
        fabasoad_log "error" "Failed to download Bearer ${version} version."
        exit 1
      fi
      mv "${CONFIG_CACHE_APP_BIN_DIR}/bearer" "${bearer_path}"
      fabasoad_log "debug" "Downloading completed"
    fi
  fi
  echo "${bearer_path}"
}
