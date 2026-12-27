{
  description = "Build Rust Cloudflare Workers with worker-build and Nixpkgs' Rust platform";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  # Used only by the split frontend/Worker integration check.
  inputs.dioxus = {
    url = "github:sagikazarmark/dioxus.nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      dioxus,
    }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
    in
    {
      lib = import ./lib/flake-lib.nix { inherit (nixpkgs) lib; };
      overlays.default = final: _: {
        workersPlatform = self.lib.makeWorkersPlatform { pkgs = final; };
      };
      devenvModules.default = import ./modules/devenv.nix self.lib;
      templates.default = {
        path = ./templates/default;
        description = "A Rust Cloudflare Worker";
      };
      formatter = eachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt);
      checks = eachSystem (
        system:
        import ./tests {
          inherit dioxus;
          pkgs = nixpkgs.legacyPackages.${system};
          workers = self;
        }
      );
    };
}
