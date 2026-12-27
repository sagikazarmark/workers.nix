# Bundles and deployments

`platform.buildWorker` compiles the crate. `platform.buildWorkerBundle` packages
one compiled Worker. `platform.buildWorkerDeployment` puts named bundles and
shared files in one directory. All three return separate Nix derivations, so
changing a migration or stylesheet doesn't change the compiled Worker unless
it's also part of the Worker's build inputs.

## One Worker

Given the `platform` and `project` from the [quick start](../README.md#quick-start):

```nix
platform.buildWorkerBundle {
  worker = platform.buildWorker project;
  assets = ./public;
  files.migrations = ./migrations;
}
```

The result contains `index.js`, `index_bg.wasm`, `assets/` and `migrations/`.
Point Wrangler's `main` at `result/index.js`, `[assets].directory` at
`result/assets` and the D1 binding's `migrations_dir` at `result/migrations`.
For a Dioxus frontend, use `assets = "${frontend}/public";`.

Only `worker` is required. The bundle omits `worker-build`'s `package.json`
and compatibility shim. Starting with `worker-build` 0.10, the bundle also
includes `index_bg.js` and any `snippets/` modules for Wrangler to bundle.
For legacy builds where the entrypoint imports the shim, the bundle includes
`worker/shim.mjs` and `worker/index.wasm` instead of `index_bg.wasm`.

## Several Workers

Given three compiled Workers, put the static files with the app and the shared
migrations at the top level:

```nix
platform.buildWorkerDeployment {
  pname = "raffle";
  inherit version;
  bundles = {
    app = platform.buildWorkerBundle {
      worker = app;
      assets = ./public;
    };
    engine = platform.buildWorkerBundle { worker = engine; };
    live = platform.buildWorkerBundle { worker = live; };
  };
  files = {
    migrations = ./migrations;
    "deploy.sh" = ./deploy.sh;
    VERSION = pkgs.writeText "VERSION" "${version}\n";
  };
}
```

This creates `app/`, `engine/` and `live/`, each with its own `index.js`,
alongside `migrations/`, `deploy.sh` and `VERSION`. `bundles` must have at
least one entry. Use the resulting directory directly or archive it separately.

## Paths and naming

- Both builders accept `files`, a mapping from relative destinations to files
  or directories. Sources can be Nix paths, derivations or paths within their
  outputs. For example, `files."db/migrations" = ./sqlite;` creates `db/`
  and copies the contents of `sqlite/` to `db/migrations/`.
- Every destination owns its subtree. `files` cannot overwrite a bundle, its
  assets or runtime files, or place files inside another declared destination.
  `index.js`, `index_bg.js`, `index_bg.wasm`, `snippets/` and `worker/` are
  reserved in a Worker bundle.
  Empty path components, `.` and `..` are rejected.
- Copies follow symlinks, preserve executable bits and must be free of Nix
  store references. A portable script should use a shebang such as
  `#!/usr/bin/env bash`.
- `pname` and `version` are optional derivation metadata. A bundle defaults to
  the Worker's package name with `-bundle` appended and the Worker's version
  (fallbacks: `worker-bundle` and `0`). A deployment defaults to
  `worker-deployment` and `0`. Add `files.VERSION` explicitly to ship a version file.
