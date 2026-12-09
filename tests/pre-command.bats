#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  TEST_TMPDIR="$(mktemp -d)"
  export TEST_TMPDIR
  export HOME="${TEST_TMPDIR}/home"
  export BUILDKITE_BUILD_CHECKOUT_PATH="${TEST_TMPDIR}/checkout"
  export BUILDKITE_ENV_FILE="${TEST_TMPDIR}/env"
  export BUILDKITE_AGENT_NAME="agent-1"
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
  unset BUILDKITE_STEP_KEY
  unset BUILDKITE_LABEL
  unset BUILDKITE_COMMAND
  unset BUILDKITE_PARALLEL_JOB
  unset BUILDKITE_PARALLEL_JOB_COUNT
  unset SETUP_GO_STEP
  unset GOBIN
  unset GOCACHE
  unset GOLANGCI_LINT_CACHE
  unset GOMODCACHE
  unset GOPATH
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
  mod)
    echo "go mod ${2:-} pwd=${PWD}" >> "${MISE_MOCK_LOG:?}"
    [ -z "${GO_MOCK_MOD_DOWNLOAD_FAIL:-}" ] || { echo "go: private.example.com/x: auth required" >&2; exit 1; }
    ;;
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
      # Like mise's Go backend, which points GOBIN inside the Go install.
      echo "export GOBIN=\"${MISE_DATA_DIR}/installs/go/${version}/bin\""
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
  grep -F "Using mise data dir: ${XDG_DATA_HOME}/mise (XDG_DATA_HOME)" <<< "${output}"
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

@test "falls back to HOME on hosted agents when buildkite-cache is off" {
  write_buildkite_agent_mock
  unset MISE_DATA_DIR
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="false"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  write_mise_mock "${HOME}/.local/share/mise"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "Using cache root: ${HOME}/.cache/setup-go-buildkite-plugin (HOME)" <<< "${output}"
  grep -F "Using mise data dir: ${HOME}/.local/share/mise (HOME)" <<< "${output}"
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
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

# Simulates a restore that extracted part of the module cache, then failed to
# clean a target, which the agent reports even without --cache-fail-on-error.
if [ "${2:-}" = "restore" ] && [ -n "${BUILDKITE_AGENT_MOCK_RESTORE_FAIL:-}" ]; then
  mkdir -p go/pkg/mod/partial
  touch go/pkg/mod/partial/file
  chmod 0555 go/pkg/mod/partial
  echo "cleanPath: permission denied" >&2
  exit 1
fi
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/buildkite-agent"
}

# Uses the default mise data dir, which Buildkite Cache moves into its agent-private root.
use_buildkite_cache_mise_dir() {
  unset MISE_DATA_DIR
  write_mise_mock "${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1/mise"
}

@test "buildkite-cache restores Go caches before installing Go and saves them after success" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  bk_cache_root="${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [ "$(grep -n 'cache restore' "${MISE_MOCK_LOG}" | cut -d: -f1)" -lt "$(grep -n '^install .*go@1.24.0' "${MISE_MOCK_LOG}" | cut -d: -f1)" ]
  grep -Fx "buildkite-agent pwd=${bk_cache_root} SETUP_GO_VERSION=1.24.0 cache restore --cache-config-file ${PWD}/buildkite-cache.yml --name setup_go_toolchain --name setup_go_modules --name setup_go_build" "${MISE_MOCK_LOG}"
  grep -F "export MISE_DATA_DIR=${bk_cache_root}/mise" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOMODCACHE=${bk_cache_root}/go/pkg/mod" "${BUILDKITE_ENV_FILE}"
  grep -F "export GOCACHE=${bk_cache_root}/go/build" "${BUILDKITE_ENV_FILE}"

  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  BUILDKITE_COMMAND_EXIT_STATUS=0 run bash hooks/post-command

  [ "${status}" -eq 0 ]
  grep -Fx "buildkite-agent pwd=${bk_cache_root} SETUP_GO_VERSION=1.24.0 cache save --cache-config-file ${PWD}/buildkite-cache.yml --name setup_go_toolchain --name setup_go_modules --name setup_go_build" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache does not save Go caches after the command fails" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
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
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--name setup_go_toolchain$"
  grep -Fx "export SETUP_GO_BUILDKITE_CACHES=setup_go_toolchain" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache finds Go module files below dir and downloads each module" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  backend="${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
  mkdir -p "${backend}/svc" "${backend}/tools/cli" "${backend}/node_modules/dep"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${backend}/svc/go.mod"
  printf 'module example.com/cli\n\ngo 1.24.0\n' > "${backend}/tools/cli/go.mod"
  printf 'module example.com/dep\n\ngo 1.24.0\n' > "${backend}/node_modules/dep/go.mod"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${backend}"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--name setup_go_modules --name setup_go_build$"
  grep -Fx "export SETUP_GO_DIR=${backend}" "${BUILDKITE_ENV_FILE}"

  # dir isn't a module itself, so go mod download runs in each module below it.
  run bash -c ". '${BUILDKITE_ENV_FILE}'; BUILDKITE_COMMAND_EXIT_STATUS=0 bash hooks/post-command"
  [ "${status}" -eq 0 ]
  [ "$(grep -F "go mod download" "${MISE_MOCK_LOG}" | sed 's/.*pwd=//')" = "${backend}/svc
${backend}/tools/cli" ]
  grep -F "cache save" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_modules"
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
  grep -F "export GOCACHE=${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1/go/build" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache is off when cache-root is set" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_CACHE_ROOT="${TEST_TMPDIR}/cache-root"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -Fx "Not using Buildkite Cache: cache-root is set" <<< "${output}"
  grep -F "Using cache root: ${TEST_TMPDIR}/cache-root (plugin cache-root configuration)" <<< "${output}"
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
  run ! grep -F "SETUP_GO_BUILDKITE_CACHES" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache is on by default on hosted agents" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -Fx "Using Buildkite Cache with the agent-private root ${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1" <<< "${output}"
  grep -F "Using cache root: ${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1 (agent-private Buildkite Cache root)" <<< "${output}"
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_toolchain --name setup_go_modules --name setup_go_build"
}

@test "buildkite-cache is off by default on self-hosted agents" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -Fx "Not using Buildkite Cache: buildkite-cache is off" <<< "${output}"
  grep -F "Using cache root: ${HOME}/.cache/setup-go-buildkite-plugin (HOME)" <<< "${output}"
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

@test "buildkite-cache skips the toolchain when the Go version is already installed" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  bk_cache_root="${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"
  mkdir -p "${bk_cache_root}/mise/installs/go/1.24.0/bin"
  printf '#!/bin/sh\n' > "${bk_cache_root}/mise/installs/go/1.24.0/bin/go"
  chmod +x "${bk_cache_root}/mise/installs/go/1.24.0/bin/go"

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

@test "buildkite-cache is off without an agent name" {
  write_buildkite_agent_mock
  unset BUILDKITE_AGENT_NAME
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -Fx "Not using Buildkite Cache: BUILDKITE_AGENT_NAME is not set" <<< "${output}"
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache gives agents whose checkouts share a parent separate roots" {
  write_buildkite_agent_mock
  unset MISE_DATA_DIR
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  for job in a b; do
    export BUILDKITE_AGENT_NAME="agent-${job}"
    export BUILDKITE_BUILD_CHECKOUT_PATH="${TEST_TMPDIR}/builds/job-${job}"
    mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}"
    write_mise_mock "${TEST_TMPDIR}/builds/.setup-go-buildkite-cache/agent-${job}/mise"
    : > "${BUILDKITE_ENV_FILE}"

    run bash hooks/pre-command

    [ "${status}" -eq 0 ]
    grep -Fx "Using Buildkite Cache with the agent-private root ${TEST_TMPDIR}/builds/.setup-go-buildkite-cache/agent-${job}" <<< "${output}"
    grep -F "export GOCACHE=${TEST_TMPDIR}/builds/.setup-go-buildkite-cache/agent-${job}/go/build" "${BUILDKITE_ENV_FILE}"
  done
}

@test "buildkite-cache starts cold when the restore fails" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  bk_cache_root="${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1"
  export BUILDKITE_AGENT_MOCK_RESTORE_FAIL=1
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"
  mkdir -p "${bk_cache_root}/go/build/old"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Buildkite Cache restore failed; starting the Go caches cold"* ]]
  [ -d "${bk_cache_root}/go/pkg/mod" ] && [ -z "$(ls -A "${bk_cache_root}/go/pkg/mod")" ]
  [ -d "${bk_cache_root}/go/build" ] && [ -z "$(ls -A "${bk_cache_root}/go/build")" ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  [ -x "${bk_cache_root}/mise/installs/go/1.24.0/bin/go" ]
  grep -Fx "export SETUP_GO_BUILDKITE_CACHES=setup_go_toolchain\\ setup_go_modules\\ setup_go_build" "${BUILDKITE_ENV_FILE}"
}

# A go on the PATH that reports GO_MOCK_VERSION, but only with GOTOOLCHAIN=local,
# so the hook can't be switched to another toolchain while checking it.
write_go_on_path_mock() {
  cat > "${TEST_TMPDIR}/mock-bin/go" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if [ "${1:-}" = "env" ] && [ "${2:-}" = "GOVERSION" ]; then
  [ "${GOTOOLCHAIN:-}" = "local" ] || { echo "go1.99.0"; exit 0; }
  # Like a mise shim: only finds Go in the mise data dir it's pointed at.
  if [ -n "${GO_MOCK_MISE_DATA_DIR:-}" ] && [ "${MISE_DATA_DIR:-${HOME}/.local/share/mise}" != "${GO_MOCK_MISE_DATA_DIR}" ]; then
    echo "go: not installed" >&2
    exit 1
  fi
  echo "go${GO_MOCK_VERSION:?}"
elif [ "${1:-}" = "env" ] && [ "${2:-}" = "-json" ]; then
  echo "{\"GOVERSION\": \"go${GO_MOCK_VERSION:?}\"}"
else
  exit 1
fi
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/go"
}

@test "buildkite-cache does not cache the toolchain in a mise data dir from the environment" {
  write_buildkite_agent_mock
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Not caching the Go toolchain in Buildkite Cache: mise's data dir ${MISE_DATA_DIR} comes from MISE_DATA_DIR"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  [ ! -L "${MISE_DATA_DIR}/installs/go" ]
  [ -x "${MISE_DATA_DIR}/installs/go/1.24.0/bin/go" ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_modules --name setup_go_build$"
}

@test "reuses mise from the PATH and installs Go with it" {
  write_buildkite_agent_mock
  # With the default latest mise-version, installing mise would call the failing curl mock.
  unset BUILDKITE_PLUGIN_SETUP_GO_MISE_VERSION
  export PATH="${MISE_DATA_DIR}/bin:${PATH}"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using mise from the PATH: ${MISE_DATA_DIR}/bin/mise"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  run ! grep -F "setup_go_toolchain" "${MISE_MOCK_LOG}"
}

@test "uses the go on the PATH when it reports the requested version" {
  write_buildkite_agent_mock
  write_go_on_path_mock
  use_buildkite_cache_mise_dir
  export GO_MOCK_VERSION="1.24.3"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using Go 1.24 from the PATH: ${TEST_TMPDIR}/mock-bin/go"* ]]
  run ! grep -E "^(install|env) " "${MISE_MOCK_LOG}"
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_modules --name setup_go_build$"
  run ! grep -F "GOROOT" "${BUILDKITE_ENV_FILE}"
}

@test "installs Go with mise when the go on the PATH is another version" {
  write_buildkite_agent_mock
  write_go_on_path_mock
  use_buildkite_cache_mise_dir
  export GO_MOCK_VERSION="1.24.30"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.3"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.3" "${MISE_MOCK_LOG}"
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_toolchain --name setup_go_modules --name setup_go_build"
}

@test "honors an explicit mise-version over a mise on the PATH" {
  write_buildkite_agent_mock
  mkdir -p "${TEST_TMPDIR}/path-mise"
  cat > "${TEST_TMPDIR}/path-mise/mise" <<'MOCK'
#!/usr/bin/env bash
echo "path mise ran: $*" >> "${MISE_MOCK_LOG:?}"
exit 1
MOCK
  chmod +x "${TEST_TMPDIR}/path-mise/mise"
  export PATH="${TEST_TMPDIR}/path-mise:${PATH}"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using mise 1.0.0 in ${MISE_DATA_DIR}/bin: mise-version is set"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
  run ! grep -F "path mise ran" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache identifies a step's build cache by key, command, and dir" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/api" "${BUILDKITE_BUILD_CHECKOUT_PATH}/worker"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/api/go.mod"
  printf 'module example.com/y\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/worker/go.mod"

  # group#key#label#command#dir#parallel job, one job per line. Jobs in a group
  # must share an identity, and groups must differ. Group a is one step's
  # parallel jobs, across builds and a rename; b and c are matrix jobs with the
  # value in the command; f is two keyless steps without a command.
  while IFS='#' read -r group key label command dir job; do
    export BUILDKITE_STEP_KEY="${key}" BUILDKITE_LABEL="${label}" BUILDKITE_STEP_ID="$RANDOM"
    BUILDKITE_COMMAND="$(printf '%b' "${command}")"
    export BUILDKITE_COMMAND BUILDKITE_PARALLEL_JOB="${job}" BUILDKITE_PARALLEL_JOB_COUNT=3
    export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/${dir}"
    : > "${BUILDKITE_ENV_FILE}"
    run bash hooks/pre-command
    [ "${status}" -eq 0 ]
    printf '%s %s\n' "${group}" "$(grep -E "^export SETUP_GO_STEP=step-[0-9a-f]{16}$" "${BUILDKITE_ENV_FILE}" | cut -d= -f2)" >> "${TEST_TMPDIR}/steps"
  done <<'JOBS'
a#test#:golang: Test 0#go vet ./...\ngo test ./...#api#0
a#test#:golang: Test 1#go vet ./...\ngo test ./...#api#1
a#test#:golang: Unit tests#go vet ./...\ngo test ./...#api#2
b#test#:golang: Test#go test -tags linux ./...#api#
c#test#:golang: Test#go test -tags darwin ./...#api#
d#test#:golang: Test#go vet ./...\ngo test ./...#worker#
e##:golang: Test#go vet ./...\ngo test ./...#api#
f##:golang: Lint##api#
f##:golang: Tests##api#
g#lint#:golang: Lint##api#
JOBS

  # Each group has exactly one identity, and no two groups share one.
  [ "$(sort -u "${TEST_TMPDIR}/steps" | wc -l)" -eq 7 ]
  [ "$(cut -d' ' -f2 "${TEST_TMPDIR}/steps" | sort -u | wc -l)" -eq 7 ]
}

@test "buildkite-cache step identity doesn't depend on the agent's build path" {
  write_buildkite_agent_mock
  unset MISE_DATA_DIR
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export BUILDKITE_STEP_KEY="test"

  for agent in agent-a agent-b; do
    export BUILDKITE_AGENT_NAME="${agent}"
    export BUILDKITE_BUILD_CHECKOUT_PATH="${TEST_TMPDIR}/builds/${agent}/pipeline"
    mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/api"
    printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/api/go.mod"
    export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/api"
    write_mise_mock "${TEST_TMPDIR}/builds/${agent}/.setup-go-buildkite-cache/${agent}/mise"
    : > "${BUILDKITE_ENV_FILE}"
    run bash hooks/pre-command
    [ "${status}" -eq 0 ]
    grep -E "^export SETUP_GO_(STEP|MOD_HASH|SRC_HASH)=" "${BUILDKITE_ENV_FILE}" > "${TEST_TMPDIR}/keys-${agent}"
  done

  [ "$(wc -l < "${TEST_TMPDIR}/keys-agent-a")" -eq 3 ]
  diff "${TEST_TMPDIR}/keys-agent-a" "${TEST_TMPDIR}/keys-agent-b"
}

@test "points GOBIN outside the cached Go install that mise env sets it to" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  bk_cache_root="${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  grep -F "setup_go_toolchain" "${MISE_MOCK_LOG}"

  run bash -c ". '${BUILDKITE_ENV_FILE}'; printf '%s\\n' \"\$GOBIN\" \"\$PATH\""
  [ "${lines[0]}" = "${bk_cache_root}/go/bin" ]
  [[ "${lines[0]}" != "${bk_cache_root}/mise/installs/go"* ]]
  [[ "${lines[1]}" == "${bk_cache_root}/go/bin:"* ]]
}

@test "keeps a GOBIN set before the hook" {
  export GOBIN="${TEST_TMPDIR}/my-bin"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]

  run bash -c ". '${BUILDKITE_ENV_FILE}'; printf '%s\\n' \"\$GOBIN\""
  [ "${output}" = "${TEST_TMPDIR}/my-bin" ]
}

@test "installs Go when a mise shim on the PATH only finds it in another data dir" {
  write_buildkite_agent_mock
  write_go_on_path_mock
  use_buildkite_cache_mise_dir
  export GO_MOCK_VERSION="1.24.0"
  export GO_MOCK_MISE_DATA_DIR="${HOME}/.local/share/mise"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [[ "${output}" != *"from the PATH: ${TEST_TMPDIR}/mock-bin/go"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH} install go@1.24.0" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache completes the module cache before saving it unless the restore was exact" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  bk_cache_root="${TEST_TMPDIR}/.setup-go-buildkite-cache/agent-1"
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/api"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/api/go.mod"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/api"

  # A miss: post-command downloads every module in dir, then saves.
  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  grep -Fx "export SETUP_GO_MODULES_COMPLETE=false" "${BUILDKITE_ENV_FILE}"
  run bash -c ". '${BUILDKITE_ENV_FILE}'; BUILDKITE_COMMAND_EXIT_STATUS=0 bash hooks/post-command"
  [ "${status}" -eq 0 ]
  [ "$(grep -n "go mod download pwd=${BUILDKITE_BUILD_CHECKOUT_PATH}/api" "${MISE_MOCK_LOG}" | cut -d: -f1)" -lt "$(grep -n "cache save" "${MISE_MOCK_LOG}" | cut -d: -f1)" ]
  grep -F "cache save" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_modules"

  # The same key again, as after an exact hit: nothing to download.
  : > "${MISE_MOCK_LOG}"
  : > "${BUILDKITE_ENV_FILE}"
  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  grep -Fx "export SETUP_GO_MODULES_COMPLETE=true" "${BUILDKITE_ENV_FILE}"
  run bash -c ". '${BUILDKITE_ENV_FILE}'; BUILDKITE_COMMAND_EXIT_STATUS=0 bash hooks/post-command"
  [ "${status}" -eq 0 ]
  run ! grep -F "go mod download" "${MISE_MOCK_LOG}"

  # A changed go.mod is a different key, so the marker no longer matches.
  printf 'module example.com/x\n\ngo 1.24.0\n\nrequire example.com/y v1.0.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/api/go.mod"
  : > "${BUILDKITE_ENV_FILE}"
  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  grep -Fx "export SETUP_GO_MODULES_COMPLETE=false" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache doesn't save the module cache when go mod download fails" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  run bash -c ". '${BUILDKITE_ENV_FILE}'; GO_MOCK_MOD_DOWNLOAD_FAIL=1 BUILDKITE_COMMAND_EXIT_STATUS=0 bash hooks/post-command"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Not saving the Go module cache: go mod download failed in ${BUILDKITE_BUILD_CHECKOUT_PATH}"* ]]
  grep -F "cache save" "${MISE_MOCK_LOG}" | grep -E -- "--cache-config-file [^ ]+ --name setup_go_toolchain --name setup_go_build$"
}

@test "takes the Go version from a go.work above dir and hashes the workspace" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/services/api" "${BUILDKITE_BUILD_CHECKOUT_PATH}/services/worker"
  printf 'go 1.25.4\n\nuse (\n\t./services/api\n\t./services/worker\n)\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.work"
  printf 'module example.com/api\n\ngo 1.25.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/services/api/go.mod"
  printf 'module example.com/worker\n\ngo 1.25.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/services/worker/go.mod"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/services/api"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using Go version: 1.25.4 (${BUILDKITE_BUILD_CHECKOUT_PATH}/go.work)"* ]]
  grep -F "install pwd=${BUILDKITE_BUILD_CHECKOUT_PATH}/services/api install go@1.25.4" "${MISE_MOCK_LOG}"
  grep -E "^export SETUP_GO_MOD_HASH=" "${BUILDKITE_ENV_FILE}" > "${TEST_TMPDIR}/before"

  # Another workspace module's go.mod is part of the module key.
  printf 'module example.com/worker\n\ngo 1.25.0\n\nrequire example.com/z v1.0.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/services/worker/go.mod"
  : > "${BUILDKITE_ENV_FILE}"
  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  run ! diff "${TEST_TMPDIR}/before" <(grep -E "^export SETUP_GO_MOD_HASH=" "${BUILDKITE_ENV_FILE}")

  # GOWORK=off makes Go ignore the go.work, so setup-go does too.
  export GOWORK=off
  : > "${BUILDKITE_ENV_FILE}"
  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using Go version: 1.25.0 (${BUILDKITE_BUILD_CHECKOUT_PATH}/services/api/go.mod)"* ]]
}

@test "resolves a relative dir so its mise config is used" {
  export MISE_MOCK_CONFIG_GO_VERSION="1.25.3"
  mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
  printf 'go 1.25.3\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/.tool-versions"
  printf 'module example.com/x\n\ngo 1.25.4\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/go.mod"
  export BUILDKITE_PLUGIN_SETUP_GO_DIR="backend"
  hook="${PWD}/hooks/pre-command"

  cd "${BUILDKITE_BUILD_CHECKOUT_PATH}"
  run bash "${hook}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using Go version: 1.25.3 (${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/.tool-versions)"* ]]
  grep -Fx "export MISE_TRUSTED_CONFIG_PATHS=${BUILDKITE_BUILD_CHECKOUT_PATH}/backend" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache hashes tracked Go files from git, and the files themselves outside git" {
  write_buildkite_agent_mock
  use_buildkite_cache_mise_dir
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  checkout="${BUILDKITE_BUILD_CHECKOUT_PATH}"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${checkout}/go.mod"
  printf 'package main\n' > "${checkout}/main.go"

  src_hash() {
    : > "${BUILDKITE_ENV_FILE}"
    run bash hooks/pre-command
    [ "${status}" -eq 0 ]
    grep -E "^export SETUP_GO_SRC_HASH=[0-9a-f]{16}$" "${BUILDKITE_ENV_FILE}"
  }

  # Outside git, a file's contents count.
  no_git_1="$(src_hash)"
  printf 'package main\n\nfunc main() {}\n' > "${checkout}/main.go"
  [ "$(src_hash)" != "${no_git_1}" ]

  command -v git >/dev/null 2>&1 || skip "git is not installed"
  git -C "${checkout}" init -q
  git -C "${checkout}" add go.mod main.go
  tracked="$(src_hash)"
  # Untracked files, including ones under node_modules, don't count.
  mkdir -p "${checkout}/node_modules/pkg" "${checkout}/gen"
  printf 'package pkg\n' > "${checkout}/node_modules/pkg/x.go"
  printf 'package gen\n' > "${checkout}/gen/gen.go"
  [ "$(src_hash)" = "${tracked}" ]
  # A staged change does.
  printf 'package main\n\nfunc main() { println() }\n' > "${checkout}/main.go"
  git -C "${checkout}" add main.go
  [ "$(src_hash)" != "${tracked}" ]
}

@test "puts a pinned mise first on the PATH even when Go comes from the PATH" {
  write_go_on_path_mock
  mkdir -p "${TEST_TMPDIR}/path-mise"
  printf '#!/bin/sh\necho 2000.1.1 linux-x64\n' > "${TEST_TMPDIR}/path-mise/mise"
  chmod +x "${TEST_TMPDIR}/path-mise/mise"
  export PATH="${TEST_TMPDIR}/path-mise:${PATH}"
  export GO_MOCK_VERSION="1.24.0"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Using Go 1.24.0 from the PATH"* ]]

  run bash -c ". '${BUILDKITE_ENV_FILE}'; command -v mise"
  [ "${output}" = "${MISE_DATA_DIR}/bin/mise" ]
}
