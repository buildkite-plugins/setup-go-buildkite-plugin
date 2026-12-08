#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  TEST_TMPDIR="$(mktemp -d)"
  export TEST_TMPDIR
  export HOME="${TEST_TMPDIR}/home"
  export BUILDKITE_BUILD_CHECKOUT_PATH="${TEST_TMPDIR}/checkout"
  export BUILDKITE_ENV_FILE="${TEST_TMPDIR}/env"
  export BUILDKITE_PLUGIN_SETUP_GO_MISE_VERSION="1.0.0"
  export MISE_MOCK_CONFIG_GO_VERSION="1.0.0"
  export PATH="${TEST_TMPDIR}/mock-bin:${PATH}"

  mkdir -p "${HOME}" "${BUILDKITE_BUILD_CHECKOUT_PATH}" "${TEST_TMPDIR}/mock-bin"
  write_unexpected_install_mock curl
  write_unexpected_install_mock tar

  export MISE_DATA_DIR="${TEST_TMPDIR}/mise-data"
  write_mise_mock "${MISE_DATA_DIR}"

  export MISE_MOCK_LOG="${TEST_TMPDIR}/mise.log"
  : > "${MISE_MOCK_LOG}"

  unset BUILDKITE_PLUGIN_SETUP_GO_CACHE_ROOT
  unset BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE
  unset SETUP_GO_BUILDKITE_CACHES
  unset SETUP_GO_VERSION
  unset SETUP_GO_BUILDKITE_CACHE_DIR
  unset BUILDKITE_PLUGIN_SETUP_GO_DIR
  unset BUILDKITE_PLUGIN_SETUP_GO_VERSION
  unset BUILDKITE_PLUGIN_SETUP_GO_VERSION_FILE
  unset BUILDKITE_PLUGIN_CACHE_ROOT
  unset BUILDKITE_PLUGIN_DIR
  unset BUILDKITE_PLUGIN_MISE_VERSION
  unset BUILDKITE_PLUGIN_VERSION
  unset BUILDKITE_PLUGIN_VERSION_FILE
  unset BUILDKITE_PLUGIN__CACHE_ROOT
  unset BUILDKITE_PLUGIN__DIR
  unset BUILDKITE_PLUGIN__MISE_VERSION
  unset BUILDKITE_PLUGIN__VERSION
  unset BUILDKITE_PLUGIN__VERSION_FILE
  unset BUILDKITE_COMPUTE_TYPE
  unset BUILDKITE_PLUGINS
  unset GOBIN
  unset GOCACHE
  unset GOLANGCI_LINT_CACHE
  unset GOMODCACHE
  unset GOPATH
  unset MISE_HOSTED_CACHE_VOLUME_ROOT
  unset SETUP_GO_HOSTED_CACHE_VOLUME_ROOT
  unset XDG_DATA_HOME
  unset XDG_CACHE_HOME
}

write_mise_mock() {
  local data_dir="$1"

  mkdir -p "${data_dir}/bin"

  cat > "${data_dir}/bin/mise" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail

log_file="${MISE_MOCK_LOG:?}"
cmd="${1:-}"

resolve_version() {
  case "${1:-}" in
    go@*)
      printf '%s' "${1#go@}"
      ;;
    go)
      printf '%s' "${MISE_MOCK_CONFIG_GO_VERSION:-1.0.0}"
      ;;
    *)
      printf '%s' "${1:-}"
      ;;
  esac
}

write_go_mock() {
  local version="$1"
  local go_root="${MISE_DATA_DIR}/installs/go/${version}"

  mkdir -p "${go_root}/bin"
  cat > "${go_root}/bin/go" <<'GO'
#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  env)
    if [ "${2:-}" = "-json" ]; then
      version="${GOROOT##*/}"
      cat <<JSON
{
  "GOVERSION": "go${version}",
  "GOROOT": "${GOROOT:-}",
  "GOPATH": "${GOPATH:-}",
  "GOMODCACHE": "${GOMODCACHE:-}",
  "GOCACHE": "${GOCACHE:-}",
  "GOBIN": "${GOBIN:-}"
}
JSON
    else
      exit 1
    fi
    ;;
  *)
    exit 1
    ;;
esac
GO
  chmod +x "${go_root}/bin/go"
}

case "${cmd}" in
  --version|version)
    echo "1.0.0 linux-x64 (2026-03-19)"
    ;;
  install)
    if [ -n "${2:-}" ]; then
      write_go_mock "$(resolve_version "${2}")"
    fi
    echo "install pwd=${PWD} $*" >> "${log_file}"
    ;;
  env)
    if [ "${2:-}" = "--shell" ] && [ "${3:-}" = "bash" ] && [ -n "${4:-}" ]; then
      version="$(resolve_version "${4}")"
      echo "export GOROOT=\"${MISE_DATA_DIR}/installs/go/${version}\""
      echo "export PATH=\"${MISE_DATA_DIR}/installs/go/${version}/bin:\$PATH\""
      echo "env pwd=${PWD} $*" >> "${log_file}"
    else
      exit 1
    fi
    ;;
  ls)
    if [ -f "${PWD}/.tool-versions" ]; then
      source_path="${PWD}/.tool-versions"
    elif [ -f "${PWD}/mise.toml" ]; then
      source_path="${PWD}/mise.toml"
    elif [ -f "${PWD}/.mise.toml" ]; then
      source_path="${PWD}/.mise.toml"
    else
      echo "[]"
      exit 0
    fi

    cat <<JSON
[
  {
    "version": "${MISE_MOCK_CONFIG_GO_VERSION:-1.0.0}",
    "source": {
      "path": "${source_path}"
    }
  }
]
JSON
    ;;
  *)
    echo "unexpected command: $*" >&2
    exit 1
    ;;
esac
MOCK
  chmod +x "${data_dir}/bin/mise"
}

write_unexpected_install_mock() {
  local tool="$1"

  cat > "${TEST_TMPDIR}/mock-bin/${tool}" <<MOCK
#!/usr/bin/env bash
set -euo pipefail
echo "unexpected ${tool} invocation" >&2
exit 1
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/${tool}"
}

teardown() {
  rm -rf "${TEST_TMPDIR}"
}

setup_install_mocks() {
  cat > "${TEST_TMPDIR}/mock-bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf 'mock archive'
MOCK

  cat > "${TEST_TMPDIR}/mock-bin/tar" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail

dest=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -C)
      dest="$2"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

mkdir -p "${dest}/mise/bin"
cat > "${dest}/mise/bin/mise" <<'INNER'
#!/usr/bin/env bash
set -euo pipefail

write_go_mock() {
  local version="$1"
  local go_root="${MISE_DATA_DIR}/installs/go/${version}"

  mkdir -p "${go_root}/bin"
  cat > "${go_root}/bin/go" <<'GO'
#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  env)
    if [ "${2:-}" = "-json" ]; then
      version="${GOROOT##*/}"
      cat <<JSON
{
  "GOVERSION": "go${version}",
  "GOROOT": "${GOROOT:-}",
  "GOPATH": "${GOPATH:-}",
  "GOMODCACHE": "${GOMODCACHE:-}",
  "GOCACHE": "${GOCACHE:-}",
  "GOBIN": "${GOBIN:-}"
}
JSON
    else
      exit 1
    fi
    ;;
  *)
    exit 1
    ;;
esac
GO
  chmod +x "${go_root}/bin/go"
}

case "${1:-}" in
  --version|version)
    echo "1.0.0 linux-x64 (2026-03-19)"
    ;;
  install)
    if [ -n "${2:-}" ]; then
      case "${2}" in
        go@*)
          version="${2#go@}"
          ;;
        go)
          version="${MISE_MOCK_CONFIG_GO_VERSION:-1.0.0}"
          ;;
        *)
          version="${2}"
          ;;
      esac
      write_go_mock "${version}"
    fi
    ;;
  env)
    if [ "${2:-}" = "--shell" ] && [ "${3:-}" = "bash" ] && [ -n "${4:-}" ]; then
      case "${4}" in
        go@*)
          version="${4#go@}"
          ;;
        go)
          version="${MISE_MOCK_CONFIG_GO_VERSION:-1.0.0}"
          ;;
        *)
          version="${4}"
          ;;
      esac
      echo "export GOROOT=\"${MISE_DATA_DIR}/installs/go/${version}\""
      echo "export PATH=\"${MISE_DATA_DIR}/installs/go/${version}/bin:\$PATH\""
    else
      exit 1
    fi
    ;;
  ls)
    if [ -f "${PWD}/.tool-versions" ]; then
      source_path="${PWD}/.tool-versions"
    elif [ -f "${PWD}/mise.toml" ]; then
      source_path="${PWD}/mise.toml"
    elif [ -f "${PWD}/.mise.toml" ]; then
      source_path="${PWD}/.mise.toml"
    else
      echo "[]"
      exit 0
    fi

    cat <<JSON
[
  {
    "version": "${MISE_MOCK_CONFIG_GO_VERSION:-1.0.0}",
    "source": {
      "path": "${source_path}"
    }
  }
]
JSON
    ;;
  *)
    echo "unexpected installed command: $*" >&2
    exit 1
    ;;
esac
INNER
chmod +x "${dest}/mise/bin/mise"
MOCK

  chmod +x "${TEST_TMPDIR}/mock-bin/curl" "${TEST_TMPDIR}/mock-bin/tar"
}

@test "uses plugin version config and exports Go cache environment" {
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  grep -F "env pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} env --shell bash go@1.24.0" "${MISE_MOCK_LOG}"
  grep -F "export GOCACHE=${HOME}/.cache/setup-go-buildkite-plugin/go/build" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOMODCACHE=${HOME}/.cache/setup-go-buildkite-plugin/go/pkg/mod" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOPATH=${HOME}/.cache/setup-go-buildkite-plugin/go" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOLANGCI_LINT_CACHE=${HOME}/.cache/setup-go-buildkite-plugin/golangci-lint" "${BUILDKITE_ENV_FILE}"
  [[ "${output}" == *'"GOVERSION": "go1.24.0"'* ]]
  [[ "${output}" != *"white_check_mark"* ]]
}

@test "uses local plugin config env fallback" {
  export BUILDKITE_PLUGIN__VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
}

@test "exports Go environment in the hook shell" {
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash -c "
    . hooks/pre-command >/dev/null
    env | grep -Fx 'GOCACHE=${HOME}/.cache/setup-go-buildkite-plugin/go/build'
    env | grep -Fx 'GOMODCACHE=${HOME}/.cache/setup-go-buildkite-plugin/go/pkg/mod'
    env | grep -Fx 'GOPATH=${HOME}/.cache/setup-go-buildkite-plugin/go'
    env | grep -Fx 'GOLANGCI_LINT_CACHE=${HOME}/.cache/setup-go-buildkite-plugin/golangci-lint'
    env | grep -Fx 'MISE_TRUSTED_CONFIG_PATHS=${BUILDKITE_BUILD_CHECKOUT_PATH}'
    case \":\$PATH:\" in
      *\":${HOME}/.cache/setup-go-buildkite-plugin/go/bin:\"*) ;;
      *) exit 1 ;;
    esac
    case \":\$PATH:\" in
      *\":${MISE_DATA_DIR}/installs/go/1.24.0/bin:\"*) ;;
      *) exit 1 ;;
    esac
  "

  [ "${status}" -eq 0 ]
}

@test "resolves version from go.mod toolchain" {
  cat > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod" <<'EOF'
module example.com/test

go 1.23.0
toolchain go1.23.5
EOF

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.23.5" "${MISE_MOCK_LOG}"
  [[ "${output}" == *"Using Go version: 1.23.5"* ]]
}

@test "falls back to go directive when toolchain is default" {
  cat > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod" <<'EOF'
module example.com/test

go 1.23.0
toolchain default
EOF

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.23.0" "${MISE_MOCK_LOG}"
  [[ "${output}" == *"Using Go version: 1.23.0"* ]]
}

@test "uses version-file relative to dir" {
  subdir="${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
  mkdir -p "${subdir}"
  printf '1.22.7\n' > "${subdir}/.go-version"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${subdir}"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION_FILE=".go-version"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${subdir} install go@1.22.7" "${MISE_MOCK_LOG}"
}

@test "parses version-file from mise.toml table syntax" {
  subdir="${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
  mkdir -p "${subdir}"
  cat > "${subdir}/mise.toml" <<'EOF'
[tools.go]
version = "1.22.7"
EOF
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${subdir}"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION_FILE="mise.toml"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${subdir} install go@1.22.7" "${MISE_MOCK_LOG}"
}

@test "uses repo go from mise.toml and shared mise data dir defaults" {
  unset MISE_DATA_DIR
  export MISE_MOCK_CONFIG_GO_VERSION="1.24.0"
  export XDG_DATA_HOME="${TEST_TMPDIR}/xdg-data"
  cat > "${BUILDKITE_BUILD_CHECKOUT_PATH}/mise.toml" <<'EOF'
[tools.go]
version = "1.24.0"
EOF
  write_mise_mock "${XDG_DATA_HOME}/mise"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using mise data dir: ${XDG_DATA_HOME}/mise (XDG_DATA_HOME fallback)" <<< "${output}"
  grep -F "Using Go version: 1.24.0 (${BUILDKITE_BUILD_CHECKOUT_PATH}/mise.toml)" <<< "${output}"
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go" "${MISE_MOCK_LOG}"
  grep -F "env pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} env --shell bash go" "${MISE_MOCK_LOG}"
  grep -F "export MISE_DATA_DIR=${XDG_DATA_HOME}/mise" "${BUILDKITE_ENV_FILE}"
}

@test "uses repo go from .tool-versions" {
  unset MISE_DATA_DIR
  export MISE_MOCK_CONFIG_GO_VERSION="1.24.0"
  export XDG_DATA_HOME="${TEST_TMPDIR}/xdg-data"
  printf 'go 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/.tool-versions"
  write_mise_mock "${XDG_DATA_HOME}/mise"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using Go version: 1.24.0 (${BUILDKITE_BUILD_CHECKOUT_PATH}/.tool-versions)" <<< "${output}"
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go" "${MISE_MOCK_LOG}"
  grep -F "env pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} env --shell bash go" "${MISE_MOCK_LOG}"
}

@test "uses hosted cache volume automatically when buildkite-cache is off" {
  write_buildkite_agent_mock
  hosted_cache_root="${TEST_TMPDIR}/hosted-cache"
  unset MISE_DATA_DIR
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="false"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export MISE_HOSTED_CACHE_VOLUME_ROOT="${hosted_cache_root}"
  write_mise_mock "${hosted_cache_root}/mise"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using cache root: ${hosted_cache_root}/setup-go (Buildkite hosted agent cache volume)" <<< "${output}"
  grep -F "Using mise data dir: ${hosted_cache_root}/mise (Buildkite hosted agent cache volume)" <<< "${output}"
  grep -F "export MISE_DATA_DIR=${hosted_cache_root}/mise" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOCACHE=${hosted_cache_root}/setup-go/go/build" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOLANGCI_LINT_CACHE=${hosted_cache_root}/setup-go/golangci-lint" "${BUILDKITE_ENV_FILE}"
}

@test "preserves golangci-lint cache when already set" {
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export GOLANGCI_LINT_CACHE="${TEST_TMPDIR}/custom-golangci-lint-cache"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using golangci-lint cache: ${TEST_TMPDIR}/custom-golangci-lint-cache (GOLANGCI_LINT_CACHE environment variable)" <<< "${output}"
  grep -F "export GOLANGCI_LINT_CACHE=${TEST_TMPDIR}/custom-golangci-lint-cache" "${BUILDKITE_ENV_FILE}"
}

@test "fails when no version source exists" {
  run bash hooks/pre-command

  [ "${status}" -ne 0 ]
  [[ "${output}" == *"Could not determine Go version"* ]]
}

@test "installs mise without leaking cleanup trap state" {
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  rm -f "${MISE_DATA_DIR}/bin/mise"
  setup_install_mocks

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [ -x "${MISE_DATA_DIR}/bin/mise" ]
  [[ "${output}" != *"archive: unbound variable"* ]]
}

@test "detects musl even when ldd version exits nonzero" {
  cat > "${TEST_TMPDIR}/mock-bin/uname" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  -s) echo Linux ;;
  -m) echo aarch64 ;;
esac
MOCK
  cat > "${TEST_TMPDIR}/mock-bin/ldd" <<'MOCK'
#!/usr/bin/env bash
echo 'musl libc (aarch64)' >&2
exit 1
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/uname" "${TEST_TMPDIR}/mock-bin/ldd"

  run bash -c 'source <(sed '\''$d'\'' hooks/pre-command); detect_platform'

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"linux-arm64-musl"* ]]
}

@test "default latest replaces an older cached mise release" {
  unset BUILDKITE_PLUGIN_SETUP_GO_MISE_VERSION
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  setup_install_mocks

  run bash -c '
    source <(sed '\''$d'\'' hooks/pre-command)
    latest_mise_version() { echo 2026.10.18; }
    main
  '
  echo "${output}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Downloading mise v2026.10.18 for "* ]]
}

write_buildkite_agent_mock() {
  cat > "${TEST_TMPDIR}/mock-bin/buildkite-agent" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail

if [ "${1:-}" = "--version" ]; then
  echo "buildkite-agent version ${BUILDKITE_AGENT_MOCK_VERSION:-4.17.0}, build 1234"
  exit 0
fi

echo "buildkite-agent pwd=${PWD} SETUP_GO_VERSION=${SETUP_GO_VERSION:-} $*" >> "${MISE_MOCK_LOG:?}"
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/buildkite-agent"
}

# Uses the default mise data dir, which buildkite-cache moves into the private root.
use_private_mise_dir() {
  unset MISE_DATA_DIR
  write_mise_mock "${TEST_TMPDIR}/.setup-go-buildkite-cache/mise"
}

@test "buildkite-cache restores Go caches before installing Go and saves them after success" {
  write_buildkite_agent_mock
  use_private_mise_dir
  private_root="${TEST_TMPDIR}/.setup-go-buildkite-cache"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [ "$(grep -n 'cache restore' "${MISE_MOCK_LOG}" | cut -d: -f1)" -lt "$(grep -n '^install .*go@1.24.0' "${MISE_MOCK_LOG}" | cut -d: -f1)" ]
  grep -Fx "buildkite-agent pwd=${private_root} SETUP_GO_VERSION=1.24.0 cache restore --cache-config-file ${PWD}/buildkite-cache.yml --name setup_go_toolchain --name setup_go_modules --name setup_go_build" "${MISE_MOCK_LOG}"
  [ "$(readlink "${private_root}/src")" = "${BUILDKITE_BUILD_CHECKOUT_PATH}" ]
  grep -F "export MISE_DATA_DIR=${private_root}/mise" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOMODCACHE=${private_root}/go/pkg/mod" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOCACHE=${private_root}/go/build" "${BUILDKITE_ENV_FILE}"

  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  BUILDKITE_COMMAND_EXIT_STATUS=0 run bash hooks/post-command

  [ "${status}" -eq 0 ]
  grep -Fx "buildkite-agent pwd=${private_root} SETUP_GO_VERSION=1.24.0 cache save --cache-config-file ${PWD}/buildkite-cache.yml --name setup_go_toolchain --name setup_go_modules --name setup_go_build" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache does not save Go caches after the command fails" {
  write_buildkite_agent_mock
  use_private_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]

  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  BUILDKITE_COMMAND_EXIT_STATUS=2 run bash hooks/post-command

  [ "${status}" -eq 0 ]
  run ! grep -F "cache save" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache only caches the toolchain without Go module files" {
  write_buildkite_agent_mock
  use_private_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--name setup_go_toolchain$"
  grep -Fx "export SETUP_GO_BUILDKITE_CACHES=setup_go_toolchain" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache finds Go module files below dir" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/svc"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/svc/go.mod"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--name setup_go_modules --name setup_go_build$"
  [ "$(readlink "${TEST_TMPDIR}/.setup-go-buildkite-cache/src")" = "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend" ]
}

@test "buildkite-cache leaves directories set from the environment alone" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export GOMODCACHE="${TEST_TMPDIR}/shared-modcache"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  # MISE_DATA_DIR (set in setup) and GOMODCACHE may be shared with other jobs.
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_build$"
  grep -F "export GOCACHE=${TEST_TMPDIR}/.setup-go-buildkite-cache/go/build" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache is off when cache-root is set" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_CACHE_ROOT="${TEST_TMPDIR}/cache-root"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
  run ! grep -F "SETUP_GO_BUILDKITE_CACHES" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache is on by default on hosted agents and replaces the cache volume" {
  write_buildkite_agent_mock
  use_private_mise_dir
  hosted_cache_root="${TEST_TMPDIR}/hosted-cache"
  mkdir -p "${hosted_cache_root}"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export MISE_HOSTED_CACHE_VOLUME_ROOT="${hosted_cache_root}"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using cache root: ${TEST_TMPDIR}/.setup-go-buildkite-cache (job-private Buildkite Cache root)" <<< "${output}"
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_toolchain --name setup_go_modules --name setup_go_build"
}

@test "buildkite-cache is off by default on self-hosted agents" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using cache root: ${HOME}/.cache/setup-go-buildkite-plugin (HOME fallback)" <<< "${output}"
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache is skipped on agents older than v4.0.3" {
  write_buildkite_agent_mock
  export BUILDKITE_AGENT_MOCK_VERSION="3.119.0"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"buildkite-agent cache needs agent v4.0.3 or later"* ]]
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache caches the toolchain for a preset MISE_DATA_DIR on hosted agents" {
  write_buildkite_agent_mock
  private_root="${TEST_TMPDIR}/.setup-go-buildkite-cache"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--name setup_go_toolchain$"
  [ "$(readlink "${MISE_DATA_DIR}/installs/go")" = "${private_root}/mise/installs/go" ]
  [ -x "${private_root}/mise/installs/go/1.24.0/bin/go" ]
  grep -F "export MISE_DATA_DIR=${MISE_DATA_DIR}" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache leaves other Go versions in a preset MISE_DATA_DIR alone" {
  write_buildkite_agent_mock
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  mkdir -p "${MISE_DATA_DIR}/installs/go/1.23.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"other Go versions are installed"* ]]
  [ ! -L "${MISE_DATA_DIR}/installs/go" ]
  [ -d "${MISE_DATA_DIR}/installs/go/1.23.0" ]
  run ! grep -F "setup_go_toolchain" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache skips the toolchain when the Go version is already installed" {
  write_buildkite_agent_mock
  use_private_mise_dir
  private_root="${TEST_TMPDIR}/.setup-go-buildkite-cache"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"
  mkdir -p "${private_root}/mise/installs/go/1.24.0/bin"
  printf '#!/bin/sh\n' > "${private_root}/mise/installs/go/1.24.0/bin/go"
  chmod +x "${private_root}/mise/installs/go/1.24.0/bin/go"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Go 1.24.0 is already installed"* ]]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_modules --name setup_go_build$"

  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  BUILDKITE_COMMAND_EXIT_STATUS=0 run bash hooks/post-command

  [ "${status}" -eq 0 ]
  grep -F "cache save" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_modules --name setup_go_build$"
}

@test "buildkite-cache reuses mise from the mise plugin and leaves toolchains to it" {
  write_buildkite_agent_mock
  # Without reuse, the default latest mise-version would call the failing curl mock.
  unset BUILDKITE_PLUGIN_SETUP_GO_MISE_VERSION
  export BUILDKITE_PLUGINS='[{"github.com/buildkite-plugins/mise-buildkite-plugin#v1.2.0":{"cache":true}},{"github.com/buildkite-plugins/setup-go-buildkite-plugin#v0.2.0":null}]'
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using mise from the mise plugin: ${MISE_DATA_DIR}/bin/mise"* ]]
  [[ "${output}" == *"the mise plugin manages toolchains"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_modules --name setup_go_build$"
  [ ! -L "${MISE_DATA_DIR}/installs/go" ]
}
