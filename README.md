# setup-go Buildkite Plugin

Install Go via [mise](https://mise.jdx.dev/), export the Go toolchain into the Buildkite step, and wire Go caches.

This plugin is intentionally opinionated:

- the `mise` on the PATH is used; mise is installed if missing or when `mise-version` is set
- repository-defined Go in `.tool-versions`, `mise.toml`, or `.mise.toml` is installed with `mise install go`
- otherwise Go is installed via `mise install go@<version>`, unless the `go` on the PATH already reports that version
- `mise env --shell bash ...` is appended to `$BUILDKITE_ENV_FILE`
- `GOCACHE`, `GOMODCACHE`, `GOPATH`, `GOBIN`, and `GOLANGCI_LINT_CACHE` are exported automatically
- `MISE_DATA_DIR` defaults match `buildkite-plugins/mise-buildkite-plugin` so the toolchain cache is shared

## Examples

### Pin a Go version

```yml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.2.0:
          version: 1.27.3
    command: go test ./...
```

### Read the version from `go.mod`

```yml
steps:
  - label: ":golang: Test"
    plugins:
      - setup-go#v0.2.0: ~
    command: go test ./...
```

If `version` and `version-file` are unset, the plugin searches `dir` in this order:

1. `.tool-versions`
2. `mise.toml`
3. `.mise.toml`
4. the `go.work` Go uses (`GOWORK`, or the nearest one in `dir` or a parent)
5. `go.mod`

For `go.mod` and `go.work`, `toolchain go1.x.y` wins over `go 1.x`, while `toolchain default` falls back to the `go` directive.

### Monorepo example

```yml
steps:
  - label: ":golang: Test backend"
    plugins:
      - setup-go#v0.2.0:
          dir: backend
    command: cd backend && go test ./...
```

### Buildkite Cache

On Buildkite hosted agents, the plugin restores Go modules (`GOMODCACHE`) and
builds (`GOCACHE`) from [Buildkite Cache](https://buildkite.com/docs/pipelines/configure/cache)
before the command and saves them after it succeeds. Elsewhere, set
`buildkite-cache: true`; it needs Buildkite agent v4.0.3 or later. When the
plugin installs Go into its own cache directory, it caches the toolchain too
(not on hosted agents, whose images set `MISE_DATA_DIR`).

```yml
steps:
  - label: ":golang: Test"
    key: test
    plugins:
      - setup-go#v0.2.0:
          buildkite-cache: true
    command: go test ./...
```

- Each step's build cache is identified by its `key`, command, and `dir`. Set
  `key:` so keyless steps with the same command, or no command, don't share one.
- Matrix jobs share a build cache unless the matrix value is in the command,
  such as `go test -tags {{matrix}} ./...`. Parallel jobs of a step share one.
- Directories set with `MISE_DATA_DIR`, `GOCACHE`, `GOMODCACHE`, or `GOPATH`
  aren't cached.
- Saved entries hold executables, so use a cache registry policy that stops
  untrusted builds, such as forks, from saving them.

## Upgrading to v0.2.0

- The hosted agent cache volume (`/cache/bkcache`) is no longer used; Buildkite
  Cache is on by default on hosted agents instead. Drop a `cache:` volume that
  only setup-go used.
- Without `mise-version`, the plugin uses the `mise` on the PATH instead of
  installing the latest.

## Configuration

- `version`: Go version to install, for example `1.27.3`. Highest precedence.
- `version-file`: file containing the Go version. Relative paths are resolved from `dir`.
- `dir`: directory used for version discovery and cache keys. Relative paths are resolved from the checkout. Defaults to the checkout directory. It doesn't change where the command runs.
- `mise-version`: mise version to install. Defaults to the `mise` on the PATH, or `latest` when there's none.
- `buildkite-cache` (default: `true` on Buildkite hosted agents, `false` elsewhere): restore and save Go caches with [Buildkite Cache](#buildkite-cache). Off when `cache-root` is set.
- `cache-root`: root directory for `GOCACHE`, `GOMODCACHE`, `GOPATH`, and `GOLANGCI_LINT_CACHE`. When set, `MISE_DATA_DIR` is colocated under `<cache-root>/mise`.

Without a mise on the PATH, the default follows the latest mise release and replaces a cached installation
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
- `GOBIN`
- `GOLANGCI_LINT_CACHE`

Default `MISE_DATA_DIR` values match `buildkite-plugins/mise-buildkite-plugin`:

- with Buildkite Cache on: `.setup-go-buildkite-cache/$BUILDKITE_AGENT_NAME/mise` beside the checkout
- `XDG_DATA_HOME/mise` when `XDG_DATA_HOME` is set
- `~/.local/share/mise` otherwise

The Go cache defaults under `cache-root` are:

- `GOCACHE=<cache-root>/go/build`
- `GOPATH=<cache-root>/go`
- `GOBIN=<cache-root>/go/bin`
- `GOMODCACHE=<cache-root>/go/pkg/mod`
- `GOLANGCI_LINT_CACHE=<cache-root>/golangci-lint`

With Buildkite Cache on, `<cache-root>` is `.setup-go-buildkite-cache/$BUILDKITE_AGENT_NAME` beside the checkout.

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
