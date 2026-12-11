# setup-go Buildkite Plugin

Install Go via [mise](https://mise.jdx.dev/), export the Go toolchain into the Buildkite step, and wire Go caches.

This plugin is intentionally opinionated:

- `mise` is installed if missing or at the wrong version
- repository-defined Go in `.tool-versions`, `mise.toml`, or `.mise.toml` is installed with `mise install go`
- otherwise Go is installed via `mise install go@<version>`
- `mise env --shell bash ...` is appended to `$BUILDKITE_ENV_FILE`
- `GOCACHE`, `GOMODCACHE`, `GOPATH`, and `GOLANGCI_LINT_CACHE` are exported automatically
- `MISE_DATA_DIR` defaults match `buildkite-plugins/mise-buildkite-plugin` so the toolchain cache is shared

## Examples

### Pin a Go version

```yml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1:
          version: 1.27.3
    command: go test ./...
```

### Read the version from `go.mod`

```yml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1: ~
    command: go test ./...
```

If `version` and `version-file` are unset, the plugin searches `dir` in this order:

1. `.tool-versions`
2. `mise.toml`
3. `.mise.toml`
4. `go.work`
5. `go.mod`

For `go.mod` and `go.work`, `toolchain go1.x.y` wins over `go 1.x`, while `toolchain default` falls back to the `go` directive.

### Monorepo example

```yml
steps:
  - label: ":golang: Test backend"
    plugins:
      - setup-go#v0.1.1:
          dir: backend
    command: go test ./...
```

### Hosted agent cache volumes

```yml
cache: ".buildkite/cache-volume"

steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1: ~
    command: go test ./...
```

When running on Buildkite hosted agents, the plugin automatically uses `/cache/bkcache/mise` for `MISE_DATA_DIR` and `/cache/bkcache/setup-go` for Go caches when a cache volume is attached. Buildkite only mounts that volume when the pipeline or step defines `cache`, so you still need to request one in `pipeline.yml`.

### Buildkite Cache

On agents without a cache volume, set `buildkite-cache: true` to keep Go in
[Buildkite Cache](https://buildkite.com/docs/pipelines/configure/cache):

```yaml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1:
          buildkite-cache: true
    command: go test ./...
```

The hook restores the Go toolchain, the module cache, and the build and
golangci-lint caches before Go is installed, and the `post-command` hook saves
them after the command exits 0. A restore deletes each target directory before
extracting, so with `buildkite-cache` on the plugin moves its default cache root
(and the mise data dir, unless `MISE_DATA_DIR` is set) to
`.setup-go-buildkite-cache` beside the checkout, and only restores into that
directory. Buildkite's default build path is per agent and an agent runs one job
at a time, so no other job uses it. The cache commands run from the checkout's
parent and name the root and checksum files relative to it, so entries match
across agents. Directories
set with `cache-root`, `MISE_DATA_DIR`, `GOCACHE`, `GOMODCACHE`, or
`GOLANGCI_LINT_CACHE` may be shared with other jobs, so they are saved but never
restored, except on Buildkite hosted agents, where each job has its own
ephemeral instance and every directory is safe to restore into. The toolchain caches mise's `installs/go`
directory, keyed by the requested Go version, OS, and architecture. The module cache is keyed by `go.mod`, `go.sum`, and any
workspace files, and the build caches also by `**/*.go` and `.golangci.*`; both
fall back to the newest entry for the same Go version, OS, and architecture.
Repositories without Go module files only cache the toolchain. It needs
Buildkite agent v4.0.3 or later; older agents skip it. It is skipped when the
hosted cache volume already holds the caches.

Saved entries contain executables that later jobs run, so use a cache registry
policy that stops untrusted builds, such as pull requests from forks, from
saving entries that trusted builds restore.

## Configuration

- `version`: Go version to install, for example `1.27.3`. Highest precedence.
- `version-file`: file containing the Go version. Relative paths are resolved from `dir`.
- `dir`: directory used for version discovery. Defaults to the checkout directory.
- `mise-version` (default: `latest`): mise version to install.
- `buildkite-cache` (default: `false`): restore and save the Go toolchain and caches with Buildkite Cache. See [Buildkite Cache](#buildkite-cache).
- `cache-root`: root directory for `GOCACHE`, `GOMODCACHE`, `GOPATH`, and `GOLANGCI_LINT_CACHE`. When set, `MISE_DATA_DIR` is colocated under `<cache-root>/mise`.

The default follows the latest mise release and replaces a cached installation
when its reported version differs. Mise `2026.10.17` includes the eMudhra TLS
remediation; if you pin `mise-version`, select that release or a later patched
release. Bootstrap downloads use the host's `curl` and CA trust; this plugin does
not manage the host trust store.

Go remains selected by your configuration or repository files. Select a patched
Go release (for example `1.26.10` or `1.27.3`) and rebuild retained Go-based TLS
clients as needed: updating mise does not rebuild already-installed Go executables.

## Environment

The plugin exports:

- `MISE_DATA_DIR`
- `MISE_TRUSTED_CONFIG_PATHS`
- `MISE_YES`
- `GOCACHE`
- `GOMODCACHE`
- `GOPATH`
- `GOLANGCI_LINT_CACHE`

Default `MISE_DATA_DIR` values match `buildkite-plugins/mise-buildkite-plugin`:

- hosted agents with a cache volume: `/cache/bkcache/mise`
- `XDG_DATA_HOME/mise` when `XDG_DATA_HOME` is set
- `~/.local/share/mise` otherwise

The Go cache defaults under `cache-root` are:

- `GOCACHE=<cache-root>/go/build`
- `GOPATH=<cache-root>/go`
- `GOMODCACHE=<cache-root>/go/pkg/mod`
- `GOLANGCI_LINT_CACHE=<cache-root>/golangci-lint`

`PATH` is also prefixed with `${GOBIN:-${GOPATH}/bin}` so installed Go tools remain available in later commands.

If the corresponding environment variables are already set, they take precedence over plugin configuration.

## Development

Run plugin checks locally:

```bash
mise install
docker run --rm -v "$PWD:/plugin" -w /plugin buildkite/plugin-linter --id setup-go --path /plugin
docker run --rm -v "$PWD:/plugin" -w /plugin buildkite/plugin-tester
bats tests/pre-command.bats
"$(mise where shellcheck@0.11.0)/shellcheck-v0.11.0/shellcheck" hooks/pre-command tests/pre-command.bats
```
