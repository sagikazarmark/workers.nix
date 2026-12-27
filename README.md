# workers.nix

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/workers.nix/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/workers.nix/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/sagikazarmark/workers.nix/badge?style=flat-square)](https://securityscorecards.dev/viewer/?uri=github.com/sagikazarmark/workers.nix)

Build [Rust Cloudflare Workers](https://github.com/cloudflare/workers-rs) with
Nix. Nixpkgs vendors the Cargo dependencies, then `worker-build` compiles the
crate for `wasm32-unknown-unknown` and bundles the JavaScript. The result is a
directory you can give to Wrangler.

To try it from this checkout on x86-64 Linux, run
`nix build .#checks.x86_64-linux.hello`. The compiled Worker is in `result/`.
Use `nix flake check` to run it under `workerd` as well.

## Quick start

For a new project, use the [template](templates/default):

```sh
nix flake new -t github:sagikazarmark/workers.nix hello-worker
cd hello-worker
nix build
nix develop -c wrangler dev
```

The template's `wrangler.toml` points to `result/index.js`. Run `nix build`
after changing the Rust code. Use `nix develop -c wrangler deploy --dry-run`
to check the upload locally.

For an existing project, add `workers.url = "github:sagikazarmark/workers.nix";`
to your flake inputs. Given `pkgs` for your system, this produces a derivation:

```nix
{ workers, pkgs }:
let
  project = workers.lib.projectArgs { root = ./.; };
  platform = workers.lib.platformFromCargoLock {
    inherit pkgs;
    inherit (project.cargoLock) lockFile;
  };
in
platform.buildWorker project
```

The crate needs `[lib]` with `crate-type = ["cdylib"]` and a dependency on
`worker`. Commit `Cargo.lock` and all build inputs. Configure Wrangler with
`main = "result/index.js"` and remove any `[build]` command that would rebuild
the crate. Keep the output directory together: the JavaScript imports the Wasm
module by relative path.

To ship static assets or D1 migrations with a Worker, or to package several
Workers in one directory, see [Bundles and deployments](docs/bundles.md).

## Workspaces and build options

`projectArgs` reads the package name and version (including
`version.workspace = true`) and sets the source, lockfile and working directory.
`root` is the Worker crate, `workspace` owns `Cargo.lock` and `src` includes
all path dependencies. `workspace` defaults to `root`, and `src` to `workspace`.

```nix
workers.lib.projectArgs {
  root = ./apps/worker;
  workspace = ./.;
  buildProfile = "worker"; # [profile.worker] in the workspace Cargo.toml
  buildFeatures = [ "api" ];
  buildNoDefaultFeatures = true;
  workerBuildFlags = [ "--no-opt" ];
  cargoBuildFlags = [ "--verbose" ];
  env.NO_MINIFY = "1";
}
```

`buildWorker` extends `rustPlatform.buildRustPackage`. You can also pass its
arguments directly, without `projectArgs`:

```nix
platform.buildWorker {
  pname = "example-worker";
  version = "0.1.0";
  src = ./.;
  cargoLock.lockFile = ./backend/Cargo.lock;
  cargoRoot = "backend";
  buildAndTestSubdir = "backend/apps/worker";
}
```

- `cargoRoot` and `buildAndTestSubdir` are relative to the unpacked source.
  The former locates the lockfile; the latter selects the crate. Set them
  explicitly for a custom filtered source.
- `cargoLock` controls vendoring. Use `cargoLock.outputHashes` for Git
  dependencies, or supply `cargoHash`, `cargoDeps` or `cargoVendorDir` instead.
  The source still needs a current lockfile. Cargo runs offline and frozen.
- `buildType` defaults to `"release"`. `"debug"` selects `--dev`, and
  `"profiling"` selects `--profiling`. `buildProfile` takes precedence for
  custom Cargo profiles.
- `workerBuildFlags` goes to `worker-build`; `cargoBuildFlags` goes to Cargo
  after `--`. The builder owns the crate path and output directory.
- `doCheck` defaults to `false`. Enable it for crates with native Rust tests.
  Standard hooks such as `preBuild` and `postInstall` work as usual.

## Tools

`platformFromCargoLock` reads `lockFile` or `lockFileContents` and selects
tools from your Nixpkgs. For `worker` 0.x, `worker-build` must match the major
and minor version. The `wasm-bindgen` CLI must match the locked version exactly.
The [template lockfile](templates/default/Cargo.lock) uses `worker` 0.9.0
and `wasm-bindgen` 0.2.130.

Pass `workerBuildCli` or `wasmBindgenCli` to supply a package explicitly,
including for Git or path dependencies. For older packages, you can pass
`multiverse = inputs.nixpkgs-multiverse.multiverse.${system}.versions;`
as a fallback. `versionsFromCargoLock` and `resolveTools` are also available
separately under `workers.lib`.

`workers.lib.makeWorkersPlatform { inherit pkgs; }` uses Nixpkgs defaults
without reading the lockfile. The same scope is available as
`pkgs.workersPlatform` with `workers.overlays.default`, or via
`pkgs.callPackage ./path/to/workers.nix { }` without flakes.

- `platform.workerBuild` is the wrapped CLI for development shells. It sets
  `WASM_BINDGEN_BIN`, `WASM_OPT_BIN`, `ESBUILD_BIN` and the Wasm linker so
  `worker-build` uses Nix tools rather than downloading them.
- Both constructors accept `rustPlatform` (default: `pkgs.rustPlatform`) or
  `rustToolchain` (a combined Cargo and rustc package). The platform adds
  `wasm32-unknown-unknown` to rust-overlay toolchains; other toolchains must
  already include it.
- The scope supports `overrideScope`, for example
  `platform.overrideScope (_: _: { binaryen = myBinaryen; })`.

## devenv

With `workers` as a flake input in `devenv.yaml`:

```nix
{ config, inputs, ... }:
{
  imports = [ inputs.workers.devenvModules.default ];
  workers = {
    enable = true;
    lockFile = ./Cargo.lock;
  };
  outputs.worker = config.workers.platform.buildWorker (
    inputs.workers.lib.projectArgs { root = ./.; }
  );
}
```

The module enables Rust and adds the wrapped `worker-build` to the shell.
Run `devenv build worker` to build with the shell's toolchain.

## Checks

Run `nix flake check` to build the template and a nested workspace, exercise
bundled, split-module and legacy Worker entrypoints in `workerd`, and verify
that stale lockfiles and incompatible tools fail the build.

GitHub Actions and Depot CI run the checks on x86-64 Linux, ARM64 Linux and
Apple Silicon. On x86-64 Linux they also run `bash tests/template.sh` to
generate a project from this checkout and check it with Wrangler.

### Binary cache

Set the repository variable `CACHIX_CACHE` to your Cachix cache name and
the secret `CACHIX_AUTH_TOKEN` to a token with write access. Both CI workflows
use these settings. Pull requests can read the public cache but receive no
write token. Leave `CACHIX_CACHE` unset to run without a project cache.

To reuse the cached builds locally, run `cachix use <cache-name>` and set
`nixpkgs.follows = "workers/nixpkgs";` in your flake inputs, as the template
does.

### Dioxus frontend with a Worker backend

The [integration example](tests/dioxus.nix) builds two members of
[one Cargo workspace](tests/dioxus) against a shared crate and lockfile.
[`dioxus.nix`](https://github.com/sagikazarmark/dioxus.nix) runs `dx` to
produce `public/`, and `workers.nix` runs `worker-build` to produce `worker/`.
Wrangler serves the static assets and routes `/api/*` to `worker/index.js`.

To try the assembled app locally on x86-64 Linux:

```sh
nix build .#checks.x86_64-linux.dioxusApp
cp -RL result demo
chmod -R u+w demo
nix shell --inputs-from . nixpkgs#wrangler -c wrangler dev --config demo/wrangler.toml
```

`dioxusDeploy` runs `wrangler deploy --dry-run` on the bundle. On Linux,
`dioxusBrowser` starts a local Wrangler server, opens the app in headless
Chromium, submits two names, and verifies the API responses and rendered
greetings. It also checks the Worker's 404 and 405 responses. Neither check
requires a Cloudflare account.
