# Bundles and deployments

`workersPlatform.buildWorker` compiles the crate. `workersPlatform.buildWorkerBundle` packages
one compiled Worker. `workersPlatform.buildWorkerDeployment` puts named bundles and
shared files in one directory. All three return separate Nix derivations, so
changing a migration or stylesheet doesn't change the compiled Worker unless
it's also part of the Worker's build inputs.

## One Worker

Given `workersPlatform` and `args` from [Building a Worker](../README.md#building-a-worker):

```nix
workersPlatform.buildWorkerBundle {
  worker = workersPlatform.buildWorker args;
  assets = ./public;
  files.migrations = ./migrations;
}
```

The result contains `index.js`, `index_bg.wasm`, `public/` and `migrations/`.
Point Wrangler's `main` at `result/index.js`, `[assets].directory` at
`result/public` and the D1 binding's `migrations_dir` at `result/migrations`.
For a Dioxus frontend, use `assets = "${frontend}/public";`. A file at
`public/assets/style.css` is then served at `/assets/style.css`.

**Upgrading from v0.1.0:** the default destination for `assets` changed
from `assets/` to `public/`. Update `[assets].directory` or set
`assetsDir = "assets";` in `buildWorkerBundle` to keep the previous layout.
`assetsDir` is relative to the bundle root and only applies when `assets` is set.

Only `worker` is required. The bundle omits `worker-build`'s `package.json`
and compatibility shim. Starting with `worker-build` 0.10, the bundle also
includes `index_bg.js` and any `snippets/` modules for Wrangler to bundle.
For legacy builds where the entrypoint imports the shim, the bundle includes
`worker/shim.mjs` and `worker/index.wasm` instead of `index_bg.wasm`.

## Several Workers

Given three compiled Workers, put the static files with the app and the shared
migrations at the top level:

```nix
workersPlatform.buildWorkerDeployment {
  pname = "raffle";
  inherit version;
  bundles = {
    app = workersPlatform.buildWorkerBundle {
      worker = app;
      assets = ./public;
    };
    engine = workersPlatform.buildWorkerBundle { worker = engine; };
    live = workersPlatform.buildWorkerBundle { worker = live; };
  };
  files = {
    migrations = ./migrations;
    "deploy.sh" = ./deploy.sh;
    VERSION = pkgs.writeText "VERSION" "${version}\n";
  };
}
```

This creates `app/`, `engine/` and `live/`, each with its own `index.js`,
alongside `migrations/`, `deploy.sh` and `VERSION`. The app's static files
are in `app/public/`. `bundles` must have at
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
