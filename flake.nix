{
  description = "Build Rust Cloudflare Workers with worker-build and Nixpkgs' Rust platform";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.portable-rust = {
    url = "github:sagikazarmark/portable-rust.nix/v0.3.0";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Used only by the split frontend/Worker integration check.
  inputs.dioxus = {
    url = "github:sagikazarmark/dioxus.nix";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.portable-rust.follows = "portable-rust";
    inputs.rust-overlay.follows = "portable-rust/rust-overlay";
  };

  outputs =
    {
      self,
      nixpkgs,
      portable-rust,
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
      lib = import ./lib/flake-lib.nix {
        inherit (nixpkgs) lib;
        portableRustLib = portable-rust.lib;
      };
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
