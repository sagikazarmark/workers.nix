workers:
{
  config,
  lib,
  pkgs,
  inputs,
  multiverse,
  ...
}:
let
  cfg = config.workers;
  rust = config.languages.rust;
  platform = workers.platformFromCargoLock (
    {
      inherit pkgs;
      inherit (cfg) lockFile;
      multiverse = if inputs ? nixpkgs-multiverse then multiverse else null;
      rustToolchain = rust.toolchainPackage;
    }
    // lib.filterAttrs (_: value: value != null) {
      inherit (cfg) workerBuildCli wasmBindgenCli;
    }
  );
  packageOption =
    description:
    lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      inherit description;
    };
in
{
  options.workers = {
    enable = lib.mkEnableOption "Cloudflare Workers development with Rust";
    lockFile = lib.mkOption {
      type = lib.types.path;
      description = "Cargo.lock of the Worker's Cargo workspace.";
    };
    workerBuildCli = packageOption "Override the worker-build package selected from Cargo.lock.";
    wasmBindgenCli = packageOption "Override the wasm-bindgen CLI selected from Cargo.lock.";
    platform = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      description = "Workers platform using the development shell's Rust toolchain.";
    };
  };
  config = lib.mkIf cfg.enable {
    languages.rust.enable = lib.mkDefault true;
    languages.rust.targets = lib.mkIf (rust.channel != "nixpkgs" && rust.toolchainFile == null) [
      "wasm32-unknown-unknown"
    ];
    workers.platform = platform;
    packages = [ platform.workerBuild ];
  };
}
