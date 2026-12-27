# devenv module options

Import `inputs.workers.devenvModules.default` in `devenv.nix`. See the
[configuration example](../README.md#devenv) for both input files.

| Option | Default | Description |
| --- | --- | --- |
| `workers.enable` | `false` | Enable Rust by default and add the wrapped `worker-build` to the shell. |
| `workers.lockFile` | Required when enabled | Path to the Cargo workspace's `Cargo.lock`. |
| `workers.workerBuildCli` | `null` | Override the `worker-build` package selected from the lockfile. |
| `workers.wasmBindgenCli` | `null` | Supply a `wasm-bindgen` CLI matching the locked version exactly. |
| `workers.platform` | Read-only | The [Workers platform](functions.md) using the shell's Rust toolchain and selected tools. |

The module adds `wasm32-unknown-unknown` to `languages.rust.targets` for rust-overlay
channels without a toolchain file. When using `rust-toolchain.toml`, include that target
in the file. With the `nixpkgs` channel, the chosen compiler must include the target.

If `nixpkgs-multiverse` is a devenv input, the module uses it as a fallback for CLI
versions missing from nixpkgs.
