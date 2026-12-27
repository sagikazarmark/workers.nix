{
  pkgs,
  workers,
  lockFile,
  member,
}:
let
  inherit (pkgs) lib;
  inherit (workers.lib) versionsFromCargoLock resolveTools platformFromCargoLock;
  fails = x: !(builtins.tryEval x).success;
  lockFileContents = builtins.readFile lockFile;
  nested = workers.lib.projectArgs {
    root = ../templates/default;
    src = ../templates;
    cargoLock = { inherit lockFileContents; };
  };
  vendored = workers.lib.projectArgs {
    root = ../templates/default;
    cargoVendorDir = "vendor";
  };
  versions = versionsFromCargoLock { inherit lockFileContents; };
  local = resolveTools {
    pkgs = {
      worker-build.version = "0.9.4";
      wasm-bindgen-cli.version = "0.2.131";
      wasm-bindgen-cli_0_2_130.version = "0.2.130";
    };
    inherit versions;
    multiverse = throw "a local match should not force Multiverse";
  };
  historical = resolveTools {
    pkgs.worker-build.version = "0.8.7";
    inherit versions;
    multiverse.worker-build."0.9.0".version = "0.9.0";
  };
  duplicate = versionsFromCargoLock {
    lockFileContents = lockFileContents + ''
      [[package]]
      name = "worker"
      version = "0.8.7"
    '';
  };
  patched = resolveTools {
    inherit pkgs;
    versions = versions // {
      wasmBindgenSource = "path";
    };
  };
  shell =
    (lib.evalModules {
      specialArgs = {
        inherit pkgs;
        inputs = { };
        multiverse = throw "Multiverse input is optional";
      };
      modules = [
        workers.devenvModules.default
        {
          options = {
            packages = lib.mkOption { type = lib.types.listOf lib.types.package; };
            languages.rust = {
              enable = lib.mkEnableOption "Rust";
              toolchainPackage = lib.mkOption { default = pkgs.rustc; };
              channel = lib.mkOption { default = "stable"; };
              toolchainFile = lib.mkOption { default = null; };
              targets = lib.mkOption { type = lib.types.listOf lib.types.str; };
            };
          };
          config.workers = {
            enable = true;
            inherit lockFile;
          };
        }
      ];
    }).config;
  platform = pkgs.callPackage ../. { };
  worker = platform.buildWorker member;
  invalidBundle = args: fails (platform.buildWorkerBundle ({ inherit worker; } // args)).drvPath;
  invalidDeployment = args: fails (platform.buildWorkerDeployment args).drvPath;
in
assert member.version == "0.1.0" && member.pname == "hello-worker";
assert member.cargoRoot == "workspace" && member.buildAndTestSubdir == "workspace/app";
assert nested.cargoRoot == "default" && nested.buildAndTestSubdir == "default";
assert nested.cargoLock == { inherit lockFileContents; };
assert !(vendored ? cargoLock) && vendored.cargoVendorDir == "vendor";
assert fails (
  workers.lib.projectArgs {
    root = ../templates/default;
    src = ./fixtures;
  }
);
assert versions == versionsFromCargoLock { inherit lockFile; };
assert fails (versionsFromCargoLock { });
assert fails (versionsFromCargoLock {
  inherit lockFile lockFileContents;
});
assert local.workerBuildCli.version == "0.9.4" && local.wasmBindgenCli.version == "0.2.130";
assert historical.workerBuildCli.version == "0.9.0" && fails historical.wasmBindgenCli;
assert fails duplicate.worker && fails patched.wasmBindgenCli;
assert fails (platformFromCargoLock {
  inherit pkgs lockFile;
  wasmBindgenCli.version = "0.2.129";
});
assert fails (platformFromCargoLock {
  inherit pkgs lockFile;
  workerBuildCli.version = "0.8.7";
});
assert shell.languages.rust.enable && shell.languages.rust.targets == [ "wasm32-unknown-unknown" ];
assert (builtins.head shell.packages).outPath == shell.workers.platform.workerBuild.outPath;
assert worker.drvPath != "";
assert fails (platform.buildWorker (member // { buildType = "invalid"; })).drvPath;
assert lib.all (name: invalidBundle { files.${name} = lockFile; }) [
  ""
  "/absolute"
  "a//b"
  "a/./b"
  "a/../b"
  "index.js"
  "index_bg.js"
  "index_bg.wasm"
  "snippets/module/inline0.js"
  "worker/shim.mjs"
];
assert invalidBundle {
  assets = ./fixtures;
  files."public/index.html" = lockFile;
};
assert invalidBundle {
  assets = ./fixtures;
  assetsDir = "assets";
  files."assets/index.html" = lockFile;
};
assert lib.all
  (
    assetsDir:
    invalidBundle {
      inherit assetsDir;
      assets = ./fixtures;
    }
  )
  [
    "../public"
    "/public"
    "index.js"
    "worker/public"
  ];
assert invalidDeployment { bundles = { }; };
assert invalidDeployment {
  bundles.app = worker;
  files.app = lockFile;
};
assert invalidDeployment {
  bundles."services/api" = worker;
  files.services = ./fixtures;
};
pkgs.runCommand "workers-evaluation" { } "touch $out"
