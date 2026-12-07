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
  unset SETUP_GO_BUILDKITE_CACHE_CONFIG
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

@test "uses hosted cache volume automatically when available" {
  hosted_cache_root="${TEST_TMPDIR}/hosted-cache"
  unset MISE_DATA_DIR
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

if [ "${1:-}" = "cache" ] && [ "${3:-}" = "--help" ]; then
  exit 0
fi

echo "buildkite-agent pwd=${PWD} $*" >> "${MISE_MOCK_LOG:?}"
cp "${4:?}" "${TEST_TMPDIR:?}/cache-config.yml"
MOCK
  chmod +x "${TEST_TMPDIR}/mock-bin/buildkite-agent"
}

@test "buildkite-cache restores Go caches before installing Go and saves them after success" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  [ "$(grep -n 'cache restore' "${MISE_MOCK_LOG}" | cut -d: -f1)" -lt "$(grep -n '^install .*go@1.24.0' "${MISE_MOCK_LOG}" | cut -d: -f1)" ]
  grep -F "buildkite-agent pwd=${TEST_TMPDIR} cache restore --cache-config-file" "${MISE_MOCK_LOG}"
  grep -F "      - \"${MISE_DATA_DIR}/installs/go\"" "${TEST_TMPDIR}/cache-config.yml"
  grep -F '      - ".setup-go-buildkite-cache/go/pkg/mod"' "${TEST_TMPDIR}/cache-config.yml"
  grep -F '      - checksum: ["checkout/go.mod"]' "${TEST_TMPDIR}/cache-config.yml"

  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  BUILDKITE_COMMAND_EXIT_STATUS=0 run bash hooks/post-command

  [ "${status}" -eq 0 ]
  grep -F "buildkite-agent pwd=${TEST_TMPDIR} cache save --cache-config-file ${SETUP_GO_BUILDKITE_CACHE_CONFIG}" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache does not save Go caches after the command fails" {
  write_buildkite_agent_mock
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
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  grep -F "name: setup_go_toolchain" "${SETUP_GO_BUILDKITE_CACHE_CONFIG}"
  run ! grep -F "checksum" "${SETUP_GO_BUILDKITE_CACHE_CONFIG}"
}

@test "buildkite-cache is skipped when Go caches are on the hosted cache volume" {
  write_buildkite_agent_mock
  hosted_cache_root="${TEST_TMPDIR}/hosted-cache"
  unset MISE_DATA_DIR
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export MISE_HOSTED_CACHE_VOLUME_ROOT="${hosted_cache_root}"
  write_mise_mock "${hosted_cache_root}/mise"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  run ! grep -F "buildkite-agent" "${MISE_MOCK_LOG}"
  run ! grep -F "SETUP_GO_BUILDKITE_CACHE_CONFIG" "${BUILDKITE_ENV_FILE}"
}

@test "buildkite-cache restores only into the agent-private cache root" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"
  export GOMODCACHE="${TEST_TMPDIR}/shared-modcache"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  # shellcheck disable=SC1090
  . "${BUILDKITE_ENV_FILE}"
  [ "${GOCACHE}" = "${TEST_TMPDIR}/.setup-go-buildkite-cache/go/build" ]
  # The toolchain (MISE_DATA_DIR) and GOMODCACHE come from the environment, so they may be shared.
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_build"
  run ! grep -F -- "--name setup_go_toolchain" "${MISE_MOCK_LOG}"
  run ! grep -F -- "--name setup_go_modules" "${MISE_MOCK_LOG}"
}

@test "buildkite-cache uses the same target paths on every agent" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"

  for agent in agent-a agent-b; do
    export BUILDKITE_BUILD_CHECKOUT_PATH="${TEST_TMPDIR}/builds/${agent}/org/pipeline"
    mkdir -p "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
    printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/backend/go.mod"
    export BUILDKITE_PLUGIN_SETUP_GO_DIR="${BUILDKITE_BUILD_CHECKOUT_PATH}/backend"
    : > "${BUILDKITE_ENV_FILE}"

    run bash hooks/pre-command
    [ "${status}" -eq 0 ]
    grep -A2 "target_paths" "${TEST_TMPDIR}/cache-config.yml" > "${TEST_TMPDIR}/targets-${agent}"
  done

  grep -F '      - ".setup-go-buildkite-cache/go/pkg/mod"' "${TEST_TMPDIR}/targets-agent-a"
  grep -F '"pipeline/backend/go.mod","pipeline/backend/**/*.go"' "${TEST_TMPDIR}/cache-config.yml"
  grep -F "buildkite-agent pwd=${TEST_TMPDIR}/builds/agent-b/org cache restore" "${MISE_MOCK_LOG}"
  diff "${TEST_TMPDIR}/targets-agent-a" "${TEST_TMPDIR}/targets-agent-b"
  [ -d "${TEST_TMPDIR}/builds/agent-b/org/.setup-go-buildkite-cache/go/pkg/mod" ]
}

@test "buildkite-cache restores environment-set directories on hosted agents" {
  write_buildkite_agent_mock
  export BUILDKITE_PLUGIN_SETUP_GO_BUILDKITE_CACHE="true"
  export BUILDKITE_PLUGIN_SETUP_GO_VERSION="1.24.0"
  export BUILDKITE_COMPUTE_TYPE="hosted"
  export MISE_HOSTED_CACHE_VOLUME_ROOT="${TEST_TMPDIR}/no-volume"
  export GOMODCACHE="${TEST_TMPDIR}/image-modcache"
  printf 'module example.com/x\n\ngo 1.24.0\n' > "${BUILDKITE_BUILD_CHECKOUT_PATH}/go.mod"

  run bash hooks/pre-command

  [ "${status}" -eq 0 ]
  grep -F "cache restore" "${MISE_MOCK_LOG}" | grep -F -- "--name setup_go_toolchain" | grep -F -- "--name setup_go_modules" | grep -F -- "--name setup_go_build"
}
