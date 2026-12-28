# Functions

The flake exposes `workers.lib` for reading project files and selecting tools.
The resulting `workersPlatform` builds Workers for `wasm32-unknown-unknown`.

## `workers.lib.projectArgs`

Reads `pname` and `version` from `Cargo.toml`, including `version.workspace = true`,
and prepares arguments for `buildWorker`. Pass build options alongside the paths.

| Argument | Directory | Default |
| --- | --- | --- |
| `root` | Worker crate containing `Cargo.toml` | Required |
| `workspace` | Cargo workspace containing `Cargo.lock` | `root` |
| `src` | Source tree including all path dependencies | `workspace` |

```nix
workers.lib.projectArgs {
  root = ./backend/apps/worker;
  workspace = ./backend;
  src = ./.;
}
```

For this layout the helper sets `cargoRoot = "backend"` and
`buildAndTestSubdir = "backend/apps/worker"`. Both are relative to the unpacked source.
Set them explicitly if a custom filtered source changes the directory layout.

For a local path, the helper filters out the Worker's `build/` directory, Cargo's
`target/`, `.wrangler/`, `.direnv/`, `.devenv/` and local `.env` and `.dev.vars` files.
It passes a custom source derivation through unchanged.

## `workers.lib.platformFromCargoLock`

```nix
workers.lib.platformFromCargoLock {
  inherit pkgs;
  lockFile = ./Cargo.lock;
}
```

Pass exactly one of `lockFile` and `lockFileContents`. The function combines three
helpers that you can also use independently:

- `versionsFromCargoLock { lockFile = ./Cargo.lock; }` returns `worker`, `wasmBindgen`,
  `workerSource` and `wasmBindgenSource`. A source is `null` for crates.io. Missing or
  ambiguous entries raise an error when read.
- `resolveTools { inherit pkgs versions; }` looks up `workerBuildCli` and `wasmBindgenCli`
  in nixpkgs, including versioned `wasm-bindgen-cli` packages. To fall back to older
  packages, pass `multiverse = inputs.nixpkgs-multiverse.multiverse.${system}.versions;`.
- `makeWorkersPlatform { inherit pkgs; }` creates a platform using nixpkgs defaults
  without reading a lockfile. It accepts all the overrides below.

For `worker` 0.x, `worker-build` must match the major and minor version. The
`wasm-bindgen` CLI must match the locked version exactly. Supply `workerBuildCli`
or `wasmBindgenCli` explicitly for Git or path dependencies. `platformFromCargoLock`
checks the versions of explicit overrides too.

### Platform overrides

Both constructors accept `binaryen`, `esbuild`, `lld` and `rustPlatform` from nixpkgs.
You can instead supply `rustToolchain`, a combined Cargo and rustc package. The platform
adds `wasm32-unknown-unknown` to rust-overlay toolchains; other toolchains must already
include it.

```nix
workersPlatform.overrideScope (_: _: {
  rustToolchain = (rust-overlay.lib.mkRustBin { } pkgs).stable.latest.minimal;
})
```

`workersPlatform.workerBuild` is the wrapped CLI for development shells. It sets
`WASM_BINDGEN_BIN`, `WASM_OPT_BIN`, `ESBUILD_BIN` and a default Wasm linker so
`worker-build` uses the selected Nix tools.

## `workersPlatform.buildWorker`

Extends `rustPlatform.buildRustPackage`. Pass the result of `projectArgs` or supply
the nixpkgs arguments directly:

```nix
workersPlatform.buildWorker {
  pname = "example-worker";
  version = "0.1.0";
  src = ./.;
  cargoLock.lockFile = ./backend/Cargo.lock;
  cargoRoot = "backend";
  buildAndTestSubdir = "backend/apps/worker";
}
```

- `cargoLock` controls vendoring. Use `cargoLock.outputHashes` for Git dependencies,
  or pass `cargoHash`, `cargoDeps` or `cargoVendorDir` instead of `cargoLock`.
  The source still needs a current lockfile. Cargo runs offline and frozen.
- `buildType` defaults to `"release"`. `"debug"` selects `--dev` and `"profiling"`
  selects `--profiling`. `buildProfile` takes precedence for custom Cargo profiles.
- `buildFeatures` selects Cargo features. `buildNoDefaultFeatures = true` disables
  default features.
- `workerBuildFlags` goes to `worker-build`; `cargoBuildFlags` goes to Cargo after
  `--`. Both take lists of strings. The builder sets the crate path and output directory.
- `env` supplies environment variables. With `worker-build` 0.9, `env.NO_MINIFY = "1"`
  disables JavaScript minification. It has no effect in 0.10.
- `doCheck` defaults to `false`. Enable it for crates with native Rust tests.
  Hooks such as `preBuild` and `postInstall` work as usual.

The default output contains `index.js` and `index_bg.wasm`. Starting with `worker-build`
0.10, it also includes `index_bg.js` and any `snippets/` modules. Wrangler bundles
these by default. To minify JavaScript on upload, set `minify = true` at the top
level of `wrangler.toml` or pass `--minify` to `wrangler deploy` or
`wrangler versions upload`. This does not change the Nix output.

In the legacy layout, `index.js` points to `worker/shim.mjs` and the Wasm file
is `worker/index.wasm`.

## Compiled dependency cache

```nix
let
  worker = workersPlatform.buildWorker (args // { cacheDependencies = true; });
in {
  default = worker;
  deps = worker.cargoArtifacts;
}
```

The optional first build compiles a minimal Cargo workspace generated with
Crane for `wasm32-unknown-unknown`. The second restores the compiled dependencies
and runs `worker-build` on the real source. The first run incurs extra work;
later source changes can reuse the same dependency build.

If CI pushes only selected paths, publish the build-only dependency too:
`nix build --no-link --print-out-paths .#deps | cachix push "$CACHIX_CACHE"`.

For manual reuse, pass `cargoArtifacts = workersPlatform.buildDepsOnly args;`
with matching toolchain, features, profile and Cargo flags. An explicit
`cargoArtifacts = null;` disables the cache. Use local sources with the default
Cargo target directory. For an in-tree `cargoVendorDir`, the directory must
be inside `src`; its path is relative to `cargoRoot`. Changes to vendored
crates invalidate the dependency cache.

For generated sources or nonstandard layouts, pass `dummySrc` containing a
minimal workspace with the same manifests, lockfile, stub Rust targets and
any in-tree vendor directory. Put compiler settings in `env` or the builder
arguments; application `preBuild` and `postBuild` hooks only run on the real build.

## Packaging Workers

- [`workersPlatform.buildWorkerBundle`](bundles.md#one-worker) packages a compiled Worker
  with optional assets and files such as D1 migrations.
- [`workersPlatform.buildWorkerDeployment`](bundles.md#several-workers) combines named
  bundles and shared files in a single directory.
