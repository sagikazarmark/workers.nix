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
    buildNoDefaultFeatures = true;
    buildFeatures = [ "greet" ];
    workerBuildFlags = [
      "--no-opt"
      "--no-panic-recovery"
    ];
    cargoBuildFlags = [ "--features=extra" ];
  };
  workspace = platform.buildWorker member;
in
{
  inherit hello workspace;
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
    cp ${hello}/{index.js,index_bg.wasm} .
    cp -R ${workspace} legacy
    export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    ${pkgs.wrangler}/lib/node_modules/.bin/workerd test test.capnp
    touch "$out"
  '';
  artifacts = pkgs.runCommand "check-worker-artifacts" { } ''
    test -s ${hello}/worker/shim.mjs
    test -s ${hello}/package.json
    test ! -e ${hello}/.gitignore
    test ! -e ${workspace}/index_bg.wasm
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
