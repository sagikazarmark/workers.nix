{
  inputs = {
    workers.url = "github:sagikazarmark/workers.nix";
    nixpkgs.follows = "workers/nixpkgs";
  };
  outputs =
    { workers, nixpkgs, ... }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      project = workers.lib.projectArgs { root = ./.; };
      platformFor =
        system:
        workers.lib.platformFromCargoLock {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (project.cargoLock) lockFile;
        };
    in
    {
      packages = eachSystem (system: {
        default = (platformFor system).buildWorker project;
      });
      devShells = eachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.cargo
              pkgs.rustc
              pkgs.wrangler
              (platformFor system).workerBuild
            ];
          };
        }
      );
    };
}
