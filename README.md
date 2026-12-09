# setup-go Buildkite Plugin

Installs Go with [mise](https://mise.jdx.dev/), exports it to the step, and caches Go modules and builds.

## Examples

### setup-go alone

```yml
steps:
  - label: ":golang: Test"
    key: test
    plugins:
      - setup-go#v0.2.0:
          version: 1.27.3 # optional
    command: go test ./...
```

Without `version`, setup-go reads the Go version from `dir`: `.tool-versions`, `mise.toml`, `.mise.toml`, the `go.work` Go uses, then `go.mod`.

### With the mise plugin

List the mise plugin first and Go in your `mise.toml` or `.tool-versions`. The mise plugin installs Go, and setup-go uses it and caches modules and builds.

```yml
steps:
  - label: ":golang: Test"
    key: test
    plugins:
      - mise#v1.1.6: ~
      - setup-go#v0.2.0: ~
    command: go test ./...
```

### Monorepo

```yml
steps:
  - label: ":golang: Test backend"
    key: test-backend
    plugins:
      - setup-go#v0.2.0:
          dir: backend
    command: cd backend && go test ./...
```

`dir` sets where setup-go finds the Go version and Go files. It doesn't change the directory your command runs in, so `cd` there yourself.

## Configuration

| Option | Default | Description |
| --- | --- | --- |
| `version` | | Go version, such as `1.27.3` or `1.27`. Wins over files. |
| `version-file` | | File holding the Go version, relative to `dir`. |
| `dir` | checkout | Directory to read the Go version and Go files from, relative to the checkout. |
| `mise-version` | | mise version to install, such as `2026.12.5` or `latest`. Without it, setup-go uses the `mise` on the PATH, or installs the latest. |
| `buildkite-cache` | `true` on hosted agents, else `false` | Cache Go in [Buildkite Cache](#buildkite-cache). |
| `cache-root` | | Directory for the Go caches and mise data. Turns off Buildkite Cache. |

setup-go exports `GOCACHE`, `GOMODCACHE`, `GOPATH`, `GOBIN`, `GOLANGCI_LINT_CACHE`, `MISE_DATA_DIR`, `MISE_TRUSTED_CONFIG_PATHS`, and `MISE_YES`, and puts `GOBIN` on the PATH. A Go or mise directory already set in the environment wins.

## Buildkite Cache

On Buildkite hosted agents, setup-go caches Go in [Buildkite Cache](https://buildkite.com/docs/pipelines/configure/cache) by default. Elsewhere, set `buildkite-cache: true`; it needs Buildkite agent v4.0.3 or later.

It restores before the command and saves after the command succeeds:

- Go modules (`GOMODCACHE`)
- Go builds (`GOCACHE`)
- the Go toolchain, when setup-go installs it into its own cache directory. Not on hosted agents, whose images set `MISE_DATA_DIR`.

What to know:

- Set `key:` on each Go step. Keyless steps with the same command and `dir`, or with no command (such as a plugin's command hook), share a build cache.
- Matrix jobs that differ only in `env` or `agents` share a build cache. Put the matrix value in the command, such as `go test -tags {{matrix}} ./...`, to separate them.
- Jobs of a `parallelism` step share one build cache. Editing a step's command starts its build cache cold.
- Caches in a directory you set with `MISE_DATA_DIR`, `GOCACHE`, `GOMODCACHE`, or `GOPATH` aren't saved.
- Saved entries hold executables later jobs run, so use a cache registry policy that stops untrusted builds, such as forks, from saving them.

## Upgrading to v0.2.0

- setup-go no longer uses the hosted agent cache volume (`/cache/bkcache`). Drop a `cache:` volume that only setup-go used.
- Buildkite Cache is on by default on hosted agents. Set `buildkite-cache: false` to turn it off.
- Without `mise-version`, setup-go uses the `mise` already on the PATH instead of installing the latest.

## Security

If you pin `mise-version`, use `2026.10.17` or later, which includes the eMudhra TLS remediation. Pick a patched Go release such as `1.26.10` or `1.27.3`. Downloads use the host's `curl` and CA trust.

## Development

```bash
mise install
docker run --rm -v "$PWD:/plugin" -w /plugin buildkite/plugin-linter --id setup-go --path /plugin
docker run --rm -v "$PWD:/plugin" -w /plugin buildkite/plugin-tester
bats tests/pre-command.bats
"$(mise where shellcheck@0.11.0)/shellcheck-v0.11.0/shellcheck" hooks/pre-command tests/pre-command.bats
```
