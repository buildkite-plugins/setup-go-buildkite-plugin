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

### Buildkite Cache

On Buildkite hosted agents the plugin keeps Go in
[Buildkite Cache](https://buildkite.com/docs/pipelines/configure/cache) by
default. Elsewhere, turn it on with `buildkite-cache: true`:

```yaml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1:
          buildkite-cache: true
    command: go test ./...
```

The `pre-command` hook restores the Go toolchain, the module cache, and the build
cache before Go is installed, and the `post-command` hook saves them after the
command exits 0. The caches are defined in
[`buildkite-cache.yml`](buildkite-cache.yml):

- Toolchain: mise's `installs/go` directory, keyed by the Go version, OS, and
  architecture. It's skipped when that Go version is already installed, for
  example on the image or by the mise plugin.
- Modules: `GOMODCACHE`, keyed by every `go.mod` below `dir` and any `go.work`
  files.
- Build: `GOCACHE`, keyed by the module files, every `.go` file below `dir`,
  and the step's key (or ID, for steps without a key).

The module and build caches fall back to the newest entry for the same Go
version, OS, and architecture, so a dependency or source change starts warm.
Repositories without a `go.mod` or `go.work` only cache the toolchain.

A restore deletes each target directory before extracting, so with Buildkite
Cache on the plugin keeps its caches and mise data in
`.setup-go-buildkite-cache` beside the checkout. Buildkite's build path is per
agent and an agent runs one job at a time, so no other job uses it. Directories
set with `MISE_DATA_DIR`, `GOCACHE`, `GOMODCACHE`, or `GOPATH` may be shared
with other jobs, so the plugin leaves them alone and doesn't cache them. The
exception is `MISE_DATA_DIR` on Buildkite hosted agents, whose images preset it
to `/mise`: each hosted job has its own instance, so the plugin links
`$MISE_DATA_DIR/installs/go` into `.setup-go-buildkite-cache` and caches the
toolchain there, unless other Go versions are already installed in it. Setting
`cache-root` turns Buildkite Cache off. It needs Buildkite agent v4.0.3 or
later; older agents skip it.

### With the mise plugin

On its own, setup-go installs mise and caches the Go toolchain itself, as in the
examples above. If your step already uses the
[mise plugin](https://github.com/buildkite-plugins/mise-buildkite-plugin), list
it before setup-go:

```yaml
steps:
  - label: ":golang: Test"
    plugins:
      - mise#v1.1.6: ~
      - setup-go#v0.1.1: ~
    command: go test ./...
```

setup-go then reuses the mise the mise plugin installed (ignoring
`mise-version`), and leaves toolchains to it: it doesn't cache the Go toolchain,
only the module and build caches. To have the mise plugin cache Go (with its
`cache: true` option from
[mise-buildkite-plugin#35](https://github.com/buildkite-plugins/mise-buildkite-plugin/pull/35)),
list Go in your `mise.toml` or `.tool-versions`, so the mise plugin installs it.

### Cache safety

Saved entries contain executables that later jobs run, so use a cache registry
policy that stops untrusted builds, such as pull requests from forks, from
saving entries that trusted builds restore.

### Hosted agent cache volumes

```yml
cache: ".buildkite/cache-volume"

steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.1.1:
          buildkite-cache: false
    command: go test ./...
```

With `buildkite-cache: false` on Buildkite hosted agents, the plugin uses `/cache/bkcache/mise` for `MISE_DATA_DIR` and `/cache/bkcache/setup-go` for Go caches when a cache volume is attached. Buildkite only mounts that volume when the pipeline or step defines `cache`, so you still need to request one in `pipeline.yml`.

## Configuration

- `version`: Go version to install, for example `1.27.3`. Highest precedence.
- `version-file`: file containing the Go version. Relative paths are resolved from `dir`.
- `dir`: directory used for version discovery. Defaults to the checkout directory.
- `mise-version` (default: `latest`): mise version to install. Ignored when the mise plugin ran first.
- `buildkite-cache` (default: `true` on Buildkite hosted agents, `false` elsewhere): restore and save the Go toolchain and caches with Buildkite Cache. See [Buildkite Cache](#buildkite-cache).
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

Default `MISE_DATA_DIR` values (without Buildkite Cache, they match `buildkite-plugins/mise-buildkite-plugin`):

- with Buildkite Cache on: `.setup-go-buildkite-cache/mise` beside the checkout
- hosted agents with a cache volume and Buildkite Cache off: `/cache/bkcache/mise`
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
