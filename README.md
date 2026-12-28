# workers.nix

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/workers.nix/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/workers.nix/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/sagikazarmark/workers.nix/badge?style=flat-square)](https://securityscorecards.dev/viewer/?uri=github.com/sagikazarmark/workers.nix)

Build Cloudflare Workers written in Rust with [workers-rs](https://github.com/cloudflare/workers-rs), using Nix.

- **For a single Worker:** select `worker-build` and `wasm-bindgen` from `Cargo.lock`,
  vendor the dependencies and build the JavaScript and WebAssembly offline.
- **For a Cargo workspace:** build a Worker alongside other crates, sharing the lockfile,
  dependencies and build profiles.
- **For a full-stack app:** build the frontend with [dioxus.nix](https://github.com/sagikazarmark/dioxus.nix)
  and serve it alongside the Worker's API with [Wrangler](https://developers.cloudflare.com/workers/wrangler/).

It comes as a flake library, an overlay, and a [devenv](https://devenv.sh) module.

## Quick start

```shell
nix flake init -t github:sagikazarmark/workers.nix
nix build
nix develop -c wrangler dev
```

This creates a Worker project with:

- a Rust `fetch` handler that responds with `Hello from Rust!`
- a flake that builds the Worker and a development shell with Rust, `worker-build` and Wrangler
- a `wrangler.toml` that serves the Nix build from `result/index.js`

The [template's README](templates/default/README.md) covers renaming, developing and deploying the Worker.

### Binary cache

To publish CI builds to Cachix, set the repository variable `CACHIX_CACHE` to the cache
name and the secret `CACHIX_AUTH_TOKEN` to a write token. GitHub Actions and Depot CI
only read from the cache on pull requests. To use the cache locally:

```shell
cachix use "$CACHIX_CACHE"
```

Set `CACHIX_CACHE` locally to the same name. To reuse cached builds, take nixpkgs from
this flake with `nixpkgs.follows = "workers/nixpkgs";`, as the template does.

## Usage

### Building a Worker

For an existing project, put this in `flake.nix`:

```nix
{
  inputs = {
    workers.url = "github:sagikazarmark/workers.nix";
    nixpkgs.follows = "workers/nixpkgs";
  };

  outputs = { nixpkgs, workers, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      args = workers.lib.projectArgs { root = ./.; };
      workersPlatform = workers.lib.platformFromCargoLock {
        inherit pkgs;
        inherit (args.cargoLock) lockFile;
      };
    in
    {
      packages.x86_64-linux.default = workersPlatform.buildWorker args;
    };
}
```

The crate needs `[lib]` with `crate-type = ["cdylib"]` and a dependency on `worker`.
Commit `Cargo.lock` and the source files, then run `nix build`. Set `main = "result/index.js"`
in `wrangler.toml` and remove any `[build]` command that would rebuild the crate.
Keep the output directory together: the JavaScript imports the Wasm module by relative path.

See [the function reference](docs/functions.md) for tool selection, build options and overrides.
To ship static assets or D1 migrations with a Worker, or to package several Workers
in one directory, see [Bundles and deployments](docs/bundles.md).

### Cache compiled dependencies

Set `cacheDependencies = true;` in the arguments to `buildWorker` to reuse
compiled Rust dependencies after an application edit. To publish the cache
separately, expose `worker.cargoArtifacts` as a flake package. See
[compiled dependency caching](docs/functions.md#compiled-dependency-cache).

### Building a workspace member

Replace `args` in the flake above to select a Worker in a workspace:

```nix
args = workers.lib.projectArgs {
  root = ./apps/worker;
  workspace = ./.;
  buildProfile = "worker"; # [profile.worker] in the workspace Cargo.toml
  buildFeatures = [ "api" ];
};
```

`root` contains the Worker's `Cargo.toml`. `workspace` owns `Cargo.lock` and defaults to
`root`. `src` defaults to `workspace`; set it to a parent directory if the build needs
files outside the workspace.

### Serving a Dioxus frontend

The [Dioxus example](tests/dioxus.nix) builds two members of [one Cargo workspace](tests/dioxus)
against a shared crate and lockfile. `dx` builds the frontend in `public/` and `worker-build`
builds the backend in `worker/`. [Wrangler](tests/dioxus/wrangler.toml) serves the static
assets and routes `/api/*` to `worker/index.js`.

To try it from this checkout on x86-64 Linux:

```shell
nix build .#checks.x86_64-linux.dioxusApp
cp -RL result demo
chmod -R u+w demo
nix shell --inputs-from . nixpkgs#wrangler -c wrangler dev --config demo/wrangler.toml
```

### Testing

Run `nix develop -c wrangler deploy --dry-run` in a generated project to check the upload
locally. No Cloudflare account is needed.

In this repository, `nix flake check` builds the template and a nested workspace, checks
that stale lockfiles and incompatible tools fail the build, and runs bundled, split-module
and legacy Worker entrypoints in [workerd](tests/test.capnp). It also checks the Dioxus app
with Wrangler. On Linux, a [browser test](tests/browser.cjs) submits names through the UI
and verifies the API responses and rendered greetings.

GitHub Actions and Depot CI run these checks on x86-64 Linux, ARM64 Linux and Apple Silicon.
On x86-64 Linux they also run `bash tests/template.sh` to generate and build a starter project
from the checkout.

### Overlay

`overlays.default` adds `pkgs.workersPlatform` with nixpkgs' Rust and CLI packages:

```nix
pkgs = nixpkgs.legacyPackages.${system}.appendOverlays [
  workers.overlays.default
];
```

Use `pkgs.workersPlatform.buildWorker` when the tools in nixpkgs match your lockfile.
Without flakes, `pkgs.callPackage ./path/to/workers.nix { }` gives you the same platform.

### devenv

In `devenv.yaml`:

```yaml
inputs:
  workers:
    url: github:sagikazarmark/workers.nix
    inputs:
      nixpkgs:
        follows: nixpkgs
```

In `devenv.nix`:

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

`devenv shell` provides Rust and the wrapped `worker-build`. `devenv build outputs.worker`
builds the Worker with the shell's toolchain.

## Documentation

- [Functions](docs/functions.md): project layout, tool selection and build options
- [Bundles and deployments](docs/bundles.md): package one Worker or several with shared files
- [devenv module options](docs/devenv-options.md)
- [Starter project](templates/default/README.md): development and deployment

## License

The project is licensed under the [MIT License](LICENSE).
