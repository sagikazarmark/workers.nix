{ work }:
let
  workers = builtins.getFlake (toString ../.);
  pkgs = workers.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
  platform = workers.lib.platformFromCargoLock {
    inherit pkgs;
    lockFile = ../templates/default/Cargo.lock;
  };
  project =
    name:
    let
      src = /. + "${work}/${name}";
    in
    workers.lib.projectArgs {
      inherit src;
      root = src + "/backend";
      cargoVendorDir = "vendor";
      cacheDependencies = true;
    };
  before = project "before";
  after = project "after";
  app = platform.buildWorker after;
in
assert (platform.buildWorker before).drvPath != app.drvPath;
assert (platform.buildDepsOnly before).drvPath == app.cargoArtifacts.drvPath;
app
