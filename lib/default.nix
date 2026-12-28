{
  lib,
  newScope,
  buildPackages,
  # Non-flake callers use the same source pin as the flake.
  makeCargoArtifacts ?
    let
      lock = builtins.fromJSON (builtins.readFile ../flake.lock);
      inherit (lock.nodes.${lock.nodes.root.inputs.portable-rust}.locked)
        owner
        repo
        rev
        narHash
        ;
      src = builtins.fetchTarball {
        url = "https://github.com/${owner}/${repo}/archive/${rev}.tar.gz";
        sha256 = narHash;
      };
    in
    (import (src + "/lib/flake-lib.nix") { inherit lib; }).makeCargoArtifacts,
  makeRustPlatform,
  rustPlatform,
  rustToolchain ? null,
  worker-build,
  wasm-bindgen-cli,
  workerBuildCli ? worker-build,
  wasmBindgenCli ? wasm-bindgen-cli,
  binaryen,
  esbuild,
  lld,
  runCommand,
  makeWrapper,
}:
lib.makeScope newScope (
  self:
  let
    build = self.callPackage ./build-worker.nix { };
    builders = makeCargoArtifacts { pkgs = buildPackages; } {
      build = build false;
      buildDeps = build true;
    };
    # Keep vendored crates out of Crane's workspace scan. Nixpkgs resolves
    # cargoVendorDir during postUnpack, before any preBuild hook can restore it.
    withVendor =
      depsOnly: constructDrv:
      lib.extendMkDerivation {
        inherit constructDrv;
        extendDrvArgs =
          _: args:
          let
            cached =
              depsOnly
              || (if args ? cargoArtifacts then args.cargoArtifacts != null else args.cacheDependencies or false);
            root = args.cargoRoot or null;
            base = toString (args.src.origSrc or args.src);
            vendor = builtins.toPath "${base}/${
              lib.optionalString (root != null) "${root}/"
            }${args.cargoVendorDir}";
            relative = lib.removePrefix "${base}/" vendor;
            vendorSrc = builtins.path {
              name = "worker-vendor";
              path = vendor;
              filter = args.src.filter or (_: _: true);
            };
          in
          lib.optionalAttrs (args.cargoVendorDir or null != null && cached && !(args ? dummySrc)) (
            assert lib.assertMsg (lib.hasPrefix "${base}/" vendor)
              "workers.nix: cached cargoVendorDir must be inside src";
            {
              src = lib.cleanSourceWith {
                inherit (args) src;
                filter = path: _: path != vendor;
              };
              postUnpack = ''
                vendorDir="$sourceRoot"/${lib.escapeShellArg relative}
                mkdir -p "$(dirname "$vendorDir")"
                workerVendor=${vendorSrc}
                cp -Rp "$workerVendor" "$vendorDir"
                chmod -R u+w "$vendorDir"
              ''
              + (args.postUnpack or "");
            }
          );
      };
  in
  {
    inherit
      rustToolchain
      workerBuildCli
      wasmBindgenCli
      binaryen
      esbuild
      lld
      ;

    rustPlatform =
      if self.rustToolchain == null then
        rustPlatform
      else
        let
          rust = self.rustToolchain;
          toolchain =
            if rust ? override && lib.functionArgs rust.override ? targets then
              rust.override { targets = [ "wasm32-unknown-unknown" ]; }
            else
              rust;
        in
        makeRustPlatform {
          cargo = toolchain;
          # Aggregate toolchains may lack the metadata buildRustPackage uses.
          rustc = toolchain // {
            targetPlatforms = toolchain.targetPlatforms or lib.platforms.all;
            badTargetPlatforms = toolchain.badTargetPlatforms or [ ];
          };
        };

    # worker-build uses its own downloader, even when the tools are on PATH.
    # Keep the overrides local to the CLI so it also works in a dev shell.
    workerBuild =
      runCommand "worker-build-${self.workerBuildCli.version}"
        {
          nativeBuildInputs = [ makeWrapper ];
          inherit (self.workerBuildCli) version;
          meta.mainProgram = "worker-build";
        }
        ''
          makeWrapper ${lib.getExe' self.workerBuildCli "worker-build"} "$out/bin/worker-build" \
            --set WASM_BINDGEN_BIN ${lib.getExe' self.wasmBindgenCli "wasm-bindgen"} \
            --set WASM_OPT_BIN ${lib.getExe' self.binaryen "wasm-opt"} \
            --set ESBUILD_BIN ${lib.getExe' self.esbuild "esbuild"} \
            --set-default CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_LINKER ${lib.getExe' self.lld "wasm-ld"}
        '';
    projectArgs = import ./project-args.nix { inherit lib; };
    buildWorker = withVendor false builders.build;
    buildDepsOnly = withVendor true builders.buildDepsOnly;
    inherit (self.callPackage ./bundles.nix { }) buildWorkerBundle buildWorkerDeployment;
  }
)
