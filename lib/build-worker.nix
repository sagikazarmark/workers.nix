{
  lib,
  rustPlatform,
  workerBuild,
  wasmBindgenCli,
  lld,
  jq,
}:
depsOnly:
lib.extendMkDerivation {
  constructDrv = rustPlatform.buildRustPackage;
  excludeDrvArgNames = [
    "buildProfile"
    "workerBuildFlags"
    "cargoBuildFlags"
  ];
  extendDrvArgs =
    _:
    {
      cargoRoot ? null,
      buildAndTestSubdir ? cargoRoot,
      buildType ? "release",
      buildProfile ? null,
      buildFeatures ? [ ],
      buildNoDefaultFeatures ? false,
      workerBuildFlags ? [ ],
      cargoBuildFlags ? [ ],
      nativeBuildInputs ? [ ],
      env ? { },
      passthru ? { },
      ...
    }@args:
    let
      profileFlags =
        if buildProfile != null then
          [
            "--profile"
            buildProfile
          ]
        else if buildType == "debug" then
          [ "--dev" ]
        else
          [ "--${buildType}" ];
      cargoFlags = [
        "--frozen"
      ]
      ++ lib.optional buildNoDefaultFeatures "--no-default-features"
      ++ lib.optional (buildFeatures != [ ]) "--features=${lib.concatStringsSep "," buildFeatures}"
      ++ cargoBuildFlags;
      # worker-build's profiling mode is a release build with debug info.
      cargoProfile =
        if buildProfile != null then
          buildProfile
        else if buildType == "debug" then
          "dev"
        else
          "release";
    in
    assert lib.assertMsg
      (builtins.elem buildType [
        "release"
        "debug"
        "profiling"
      ])
      "workers.nix: buildType must be release, debug or profiling; use buildProfile for custom profiles";
    {
      inherit buildAndTestSubdir;
      doCheck = args.doCheck or false;
      auditable = false;
      dontCargoUseSystemLibs = true;
      nativeBuildInputs =
        lib.optionals (!depsOnly) [
          workerBuild
          jq
        ]
        ++ nativeBuildInputs;
      env = env // {
        CARGO_NET_OFFLINE = "true";
      };
      buildPhase =
        if depsOnly then
          ''
            export HOME="$TMPDIR/home"
            mkdir -p "$HOME"
            export CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_LINKER="''${CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_LINKER:-${lib.getExe' lld "wasm-ld"}}"
            (
              ${lib.optionalString (buildAndTestSubdir != null) "cd ${lib.escapeShellArg buildAndTestSubdir}"}
              cargo build --lib --target wasm32-unknown-unknown --profile ${lib.escapeShellArg cargoProfile} ${lib.escapeShellArgs cargoFlags}
            )
          ''
        else
          args.buildPhase or ''
            export HOME="$TMPDIR/home"
            export CARGO_BUILD_JOBS="$NIX_BUILD_CORES"
            mkdir -p "$HOME"
            workerStage=$(mktemp -d)
            runHook preBuild
            (
              ${lib.optionalString (buildAndTestSubdir != null) "cd ${lib.escapeShellArg buildAndTestSubdir}"}
              # worker-build runs metadata before forwarding flags to cargo build.
              # Reject stale locks before that first command can rewrite them.
              cargo metadata --format-version 1 --all-features --frozen > "$TMPDIR/metadata.json"
              required=$(jq -er '.packages[] | select(.name == "wasm-bindgen") | .version' "$TMPDIR/metadata.json")
              installed=$(${lib.getExe' wasmBindgenCli "wasm-bindgen"} --version)
              if [[ "$installed" != "wasm-bindgen $required" ]]; then
                echo "workers.nix: Cargo.lock requires wasm-bindgen $required, found $installed" >&2
                exit 1
              fi
              worker-build ${lib.escapeShellArgs (profileFlags ++ workerBuildFlags)} \
                --out-dir "$workerStage" . -- ${lib.escapeShellArgs cargoFlags}
            )
            test -s "$workerStage/index.js"
            # --no-panic-recovery and CUSTOM_SHIM use the legacy layout.
            test -s "$workerStage/index_bg.wasm" || test -s "$workerStage/worker/index.wasm"
            runHook postBuild
          '';
      installPhase =
        args.installPhase or ''
          runHook preInstall
          mkdir -p "$out"
          cp -R "$workerStage/." "$out/"
          rm -f "$out/.gitignore"
          runHook postInstall
        '';
      passthru = passthru // {
        inherit workerBuild wasmBindgenCli;
      };
    };
}
