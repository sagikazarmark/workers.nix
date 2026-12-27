# hello-worker

A Cloudflare Worker written in Rust with [workers-rs](https://github.com/cloudflare/workers-rs),
built with [workers.nix](https://github.com/sagikazarmark/workers.nix).

## Development

```shell
nix build
nix develop -c wrangler dev
```

Open the local URL Wrangler prints. The `fetch` handler in `src/lib.rs` responds with
`Hello from Rust!`. After editing the handler, rerun `nix build` to update `result/`.
Wrangler reads `result/index.js` and the Wasm module next to it.

## Renaming

Change `name` in `wrangler.toml` to the name you want to deploy. To rename the Rust
crate too, change `name` in `Cargo.toml` and run `nix develop -c cargo check --target
wasm32-unknown-unknown` to update `Cargo.lock`. Commit the updated lockfile.

## Deployment

Build and check the upload locally:

```shell
nix build
nix develop -c wrangler deploy --dry-run
```

To publish to your Cloudflare account, sign in with `nix develop -c wrangler login`,
then run `nix develop -c wrangler deploy`.
