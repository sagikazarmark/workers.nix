{
  pkgs,
  workers,
  dioxus,
}:
let
  inherit (workers) lib;
  template = (import ../templates/default/flake.nix).outputs {
    inherit workers;
    inherit (workers.inputs) nixpkgs;
  };
  hello = template.packages.${pkgs.stdenv.hostPlatform.system}.default;
  lockFile = ../templates/default/Cargo.lock;
  platform = lib.platformFromCargoLock { inherit pkgs lockFile; };
  member = lib.projectArgs {
    root = ./fixtures/workspace/app;
    workspace = ./fixtures/workspace;
    src = ./fixtures;
    # The fixture has the same package and dependency graph as the template.
    cargoLock = { inherit lockFile; };
    prePatch = "cp ${lockFile} workspace/Cargo.lock";
    buildProfile = "worker";
    env.CARGO_BUILD_RUSTFLAGS = "--cfg worker_build_flag --check-cfg=cfg(worker_build_flag)";
    buildNoDefaultFeatures = true;
    buildFeatures = [ "greet" ];
    workerBuildFlags = [
      "--no-opt"
      "--no-panic-recovery"
    ];
    cargoBuildFlags = [ "--features=extra" ];
  };
  workspace = platform.buildWorker member;
  cached = platform.buildWorker (
    member
    // {
      cacheDependencies = true;
      preBuild = ''
        test -n "$(find workspace/target -name 'libworker-*.rlib' -print -quit)"
        # A fixed /build sandbox would otherwise hide temporary vendor paths.
        grep -Fq "$cargoDeps/worker-" workspace/target/wasm32-unknown-unknown/worker/deps/worker-*.d
        touch before-build
      '';
      postBuild = ''
        test -z "$(find workspace/target -name 'libworker-*.rlib' -newer before-build -print -quit)"
      '';
    }
  );
  bundle = platform.buildWorkerBundle {
    worker = hello;
    assets = pkgs.writeTextDir "index.html" "Hello";
    files."migrations/0001_init.sql" = pkgs.writeText "init.sql" "CREATE TABLE hello (name TEXT);";
  };
  # Model the 0.10 module graph while the pinned worker-build is still 0.9.
  graph = pkgs.runCommand "worker-module-graph" { } ''
    mkdir -p "$out/snippets/example"
    cp ${hello}/index_bg.wasm "$out/"
    echo 'export { default } from "./index_bg.js";' > "$out/index.js"
    cat > "$out/index_bg.js" <<'EOF'
    import wasm from "./index_bg.wasm";
    import { greeting } from "./snippets/example/inline0.js";
    export default { fetch() { return new Response(greeting(wasm)); } };
    EOF
    echo 'export const greeting = wasm => wasm instanceof WebAssembly.Module ? "From snippet" : "Missing Wasm";' \
      > "$out/snippets/example/inline0.js"
  '';
  deployment = platform.buildWorkerDeployment {
    pname = "example";
    version = "1.2.3";
    bundles = {
      app = bundle;
      graph = platform.buildWorkerBundle {
        worker = graph;
        assets = pkgs.writeTextDir "index.html" "Custom root";
        assetsDir = "assets";
      };
      legacy = platform.buildWorkerBundle { worker = workspace; };
    };
    files = {
      "deploy.sh" = pkgs.writeTextFile {
        name = "deploy.sh";
        executable = true;
        text = "#!/bin/sh\nexit 0\n";
      };
      "release notes/VERSION" = pkgs.writeText "VERSION" "1.2.3";
    };
  };
in
{
  inherit
    hello
    workspace
    bundle
    deployment
    ;
  dependencyCache =
    assert cached.cargoArtifacts.drvPath == (platform.buildDepsOnly member).drvPath;
    assert
      (platform.buildWorker (
        member
        // {
          cacheDependencies = true;
          cargoArtifacts = null;
        }
      )).drvPath == workspace.drvPath;
    pkgs.runCommand "check-worker-dependency-cache" { } ''
      diff -r ${workspace} ${cached}
      touch "$out"
    '';
  evaluation = import ./eval.nix {
    inherit
      pkgs
      workers
      lockFile
      member
      ;
  };
  runtime = pkgs.runCommand "check-worker-fetch" { } ''
    cp ${./test.capnp} test.capnp
    cp ${deployment}/app/{index.js,index_bg.wasm} .
    cp -R ${deployment}/{graph,legacy} .
    export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    ${pkgs.wrangler}/lib/node_modules/.bin/workerd test test.capnp
    touch "$out"
  '';
  artifacts = pkgs.runCommand "check-worker-artifacts" { } ''
    test -s ${hello}/worker/shim.mjs
    test -s ${hello}/package.json
    test ! -e ${hello}/.gitignore
    test ! -e ${workspace}/index_bg.wasm
    cd ${deployment}
    test -x deploy.sh
    grep -Fxq 1.2.3 'release notes/VERSION'
    grep -Fxq Hello app/public/index.html
    test ! -e app/assets
    grep -Fxq 'Custom root' graph/assets/index.html
    test ! -e graph/public
    grep -Fq 'CREATE TABLE hello' app/migrations/0001_init.sql
    test ! -e app/package.json
    test ! -e app/worker
    test ! -e legacy/package.json
    test -z "$(find . -type l -print -quit)"
    touch "$out"
  '';
  staleLock = pkgs.testers.testBuildFailure' {
    # Vendoring succeeds, but worker-build's initial metadata call would
    # silently refresh this lock if the builder did not check it first.
    drv = platform.buildWorker (
      member
      // {
        postPatch = ''
          substituteInPlace workspace/Cargo.toml --replace-fail '0.1.0' '0.2.0'
        '';
      }
    );
    expectedBuilderExitCode = 101;
    expectedBuilderLogEntries = [ "Cargo.lock because --frozen was passed" ];
  };
  mismatch = pkgs.testers.testBuildFailure' {
    drv =
      (platform.overrideScope (
        _: _: {
          wasmBindgenCli = pkgs.wasm-bindgen-cli_0_2_127;
        }
      )).buildWorker
        member;
    expectedBuilderLogEntries = [
      "Cargo.lock requires wasm-bindgen 0.2.130, found wasm-bindgen 0.2.127"
    ];
  };
}
// import ./dioxus.nix { inherit pkgs workers dioxus; }
