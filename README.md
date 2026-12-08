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
  architecture. Only when setup-go keeps mise's data in its own cache
  directory (no `MISE_DATA_DIR` in the environment) and has to install Go.
- Modules: `GOMODCACHE`, keyed by every `go.mod` below `dir` and any `go.work`
  files.
- Build: `GOCACHE`, keyed by the module files, every `.go` file below `dir`,
  and the step's key (or ID, for steps without a key).

The module and build caches fall back to the newest entry for the same Go
version, OS, and architecture, so a dependency or source change starts warm.
Repositories without a `go.mod` or `go.work` only cache the toolchain.

A restore deletes each target directory before extracting, so with Buildkite
Cache on the plugin keeps its caches and mise data in
`.setup-go-buildkite-cache/$BUILDKITE_AGENT_NAME` beside the checkout. An agent
runs one job at a time, so no other job uses it, even when several agents'
checkouts share a parent directory. Without `BUILDKITE_AGENT_NAME`, the plugin
doesn't use Buildkite Cache. If a restore fails, for example because the agent
can't clean a target, the plugin empties the Go cache directories and
continues without them. Directories set with `MISE_DATA_DIR`, `GOCACHE`,
`GOMODCACHE`, or `GOPATH` may be shared with other jobs, so the plugin leaves
them alone and doesn't cache them. Buildkite hosted images preset
`MISE_DATA_DIR=/mise`, so there setup-go caches modules and builds but not the
toolchain. Setting `cache-root` turns Buildkite Cache off. It needs Buildkite agent v4.0.3 or
later; older agents skip it.

### Go and mise already on the PATH

setup-go always uses mise to find the Go version from the repository's config.
If `mise` is on the PATH, setup-go uses it and ignores `mise-version`; otherwise
it installs mise. If the `go` on the PATH reports the requested version, for
example from the image or an earlier plugin, setup-go uses it without
installing or caching a toolchain, and puts that toolchain's `GOROOT/bin` first
on the PATH so a mise shim can't pick another version in a subdirectory.
Otherwise it installs Go with mise.

### With the mise plugin

On its own, setup-go installs mise and Go and caches them, as in the examples
above. If your step already uses the
[mise plugin](https://github.com/buildkite-plugins/mise-buildkite-plugin), list
it before setup-go and list Go in your `mise.toml` or `.tool-versions`:

```yaml
steps:
  - label: ":golang: Test"
    plugins:
      - mise#v1.1.6: ~
      - setup-go#v0.1.1: ~
    command: go test ./...
```

The mise plugin then installs Go, and caches it with its `cache: true` option
from
[mise-buildkite-plugin#35](https://github.com/buildkite-plugins/mise-buildkite-plugin/pull/35).
setup-go finds that Go on the PATH and only caches modules and builds. If Go
isn't in your mise config, setup-go installs it with the mise plugin's mise but
doesn't cache it, and the mise plugin won't either, since it only keeps the
tools its config lists.

### Cache safety

Saved entries contain executables that later jobs run, so use a cache registry
policy that stops untrusted builds, such as pull requests from forks, from
saving entries that trusted builds restore.

## Configuration

- `version`: Go version to install, for example `1.27.3`. Highest precedence.
- `version-file`: file containing the Go version. Relative paths are resolved from `dir`.
- `dir`: directory used for version discovery. Defaults to the checkout directory.
- `mise-version` (default: `latest`): mise version to install. Ignored when `mise` is already on the PATH.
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

The plugin picks a cache root and a mise data dir:

- With Buildkite Cache on, both live in the agent-private
  `.setup-go-buildkite-cache/$BUILDKITE_AGENT_NAME` beside the checkout (mise
  in its `mise` subdirectory).
- Otherwise the cache root is `cache-root` when set, then
  `$XDG_CACHE_HOME/setup-go-buildkite-plugin`, then
  `~/.cache/setup-go-buildkite-plugin`. The mise data dir is
  `<cache-root>/mise` when `cache-root` is set, then `$XDG_DATA_HOME/mise`,
  then `~/.local/share/mise`, where mise puts it by default.

A `MISE_DATA_DIR` from the environment always wins. The Go caches go under the
cache root:

- `GOCACHE=<cache root>/go/build`
- `GOPATH=<cache root>/go`
- `GOMODCACHE=<cache root>/go/pkg/mod`
- `GOLANGCI_LINT_CACHE=<cache root>/golangci-lint`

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
