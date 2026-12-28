{
  lib,
  portableRustLib,
}:
let
  versionsFromCargoLock =
    {
      lockFile ? null,
      lockFileContents ? null,
      ...
    }:
    assert lib.assertMsg (
      (lockFile == null) != (lockFileContents == null)
    ) "workers.nix: provide exactly one of lockFile and lockFileContents";
    let
      contents = if lockFile == null then lockFileContents else builtins.readFile lockFile;
      packages = (builtins.fromTOML contents).package;
      lookup =
        name:
        let
          matches = builtins.filter (p: p.name == name) packages;
        in
        if matches == [ ] then
          throw "workers.nix: missing ${name} in Cargo.lock"
        else if builtins.length matches > 1 then
          throw "workers.nix: ambiguous ${name} in Cargo.lock: ${
            lib.concatMapStringsSep ", " (p: "${p.version} (${p.source or "path"})") matches
          }"
        else
          builtins.head matches;
      source =
        p:
        if p.source or null == "registry+https://github.com/rust-lang/crates.io-index" then
          null
        else
          p.source or "path";
      worker = lookup "worker";
      bindgen = lookup "wasm-bindgen";
    in
    {
      worker = worker.version;
      wasmBindgen = bindgen.version;
      workerSource = source worker;
      wasmBindgenSource = source bindgen;
    };

  # worker-build 0.x checks ^0.x.0, while bindgen embeds an exact schema version.
  compatibleWorker = crate: cli: lib.versions.majorMinor cli == lib.versions.majorMinor crate;
  resolveTools =
    {
      pkgs,
      versions,
      multiverse ? null,
    }:
    let
      tools = pkgs.buildPackages or pkgs;
      resolve =
        {
          names,
          version,
          source,
          override,
          matches ? v: v == version,
        }:
        let
          local = map (name: tools.${name} or null) names;
          historical = lib.optionals (multiverse != null) (
            map (name: multiverse.${name}.${version} or null) names
          );
          compatible = p: p != null && matches p.version;
          missing = throw "workers.nix: no ${builtins.head names} compatible with ${version}; supply ${override} or update Nixpkgs";
        in
        if source != null then
          throw "workers.nix: dependency ${version} comes from ${source}; supply ${override} explicitly"
        else
          lib.findFirst compatible (lib.findFirst compatible missing historical) local;
    in
    {
      workerBuildCli = resolve {
        names = [ "worker-build" ];
        version = versions.worker;
        source = versions.workerSource or null;
        override = "workerBuildCli";
        matches = compatibleWorker versions.worker;
      };
      wasmBindgenCli = resolve {
        names = [
          "wasm-bindgen-cli_${lib.replaceStrings [ "." ] [ "_" ] versions.wasmBindgen}"
          "wasm-bindgen-cli"
        ];
        version = versions.wasmBindgen;
        source = versions.wasmBindgenSource or null;
        override = "wasmBindgenCli";
      };
    };

  makeWorkersPlatform =
    { pkgs, ... }@args:
    pkgs.buildPackages.callPackage ./. (
      { inherit (portableRustLib) makeCargoArtifacts; } // removeAttrs args [ "pkgs" ]
    );
in
{
  inherit versionsFromCargoLock resolveTools makeWorkersPlatform;
  projectArgs = import ./project-args.nix { inherit lib; };

  platformFromCargoLock =
    {
      pkgs,
      lockFile ? null,
      lockFileContents ? null,
      multiverse ? null,
      ...
    }@args:
    let
      versions = versionsFromCargoLock { inherit lockFile lockFileContents; };
      tools = resolveTools { inherit pkgs versions multiverse; };
      selected =
        tools
        // removeAttrs args [
          "lockFile"
          "lockFileContents"
          "multiverse"
        ];
    in
    assert lib.assertMsg (compatibleWorker versions.worker selected.workerBuildCli.version)
      "workers.nix: workerBuildCli ${selected.workerBuildCli.version} does not match worker ${versions.worker}";
    assert lib.assertMsg (selected.wasmBindgenCli.version == versions.wasmBindgen)
      "workers.nix: wasmBindgenCli ${selected.wasmBindgenCli.version} does not match wasm-bindgen ${versions.wasmBindgen}";
    makeWorkersPlatform selected;
}
