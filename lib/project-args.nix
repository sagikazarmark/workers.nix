{ lib }:
{
  root,
  workspace ? root,
  src ? workspace,
  cargoRoot ? null,
  buildAndTestSubdir ? null,
  cargoLock ? { },
  ...
}@args:
let
  manifest = dir: builtins.fromTOML (builtins.readFile (dir + "/Cargo.toml"));
  package = (manifest root).package;
  relative =
    dir: option:
    if toString dir == toString src then
      null
    else if lib.hasPrefix "${toString src}/" (toString dir) then
      lib.removePrefix "${toString src}/" (toString dir)
    else
      throw "workers.nix: ${toString dir} must be inside src; set ${option} for a custom source";
  workspaceDir = if cargoRoot != null then cargoRoot else relative workspace "cargoRoot";
  crateDir =
    if buildAndTestSubdir != null then
      buildAndTestSubdir
    else if toString root == toString workspace then
      workspaceDir
    else
      relative root "buildAndTestSubdir";
  otherVendor = args ? cargoHash || args ? cargoDeps || args ? cargoVendorDir;
in
{
  pname = package.name;
  version =
    if package.version.workspace or false then
      (manifest workspace).workspace.package.version
    else
      package.version or "0.0.0";
  src =
    if builtins.isPath src then
      lib.cleanSourceWith {
        inherit src;
        filter =
          path: type:
          let
            name = baseNameOf path;
          in
          lib.cleanSourceFilter path type
          && !(
            type == "directory"
            && builtins.elem name [
              "target"
              ".direnv"
              ".devenv"
              ".wrangler"
            ]
          )
          && path != "${toString root}/build"
          && !(lib.hasPrefix ".dev.vars" name || name == ".env" || lib.hasPrefix ".env." name);
      }
    else
      src;
}
// lib.optionalAttrs (workspaceDir != null) { cargoRoot = workspaceDir; }
// lib.optionalAttrs (crateDir != null) { buildAndTestSubdir = crateDir; }
// lib.optionalAttrs (!otherVendor) {
  cargoLock =
    lib.optionalAttrs (!(cargoLock ? lockFileContents)) { lockFile = workspace + "/Cargo.lock"; }
    // cargoLock;
}
// removeAttrs args [
  "root"
  "workspace"
  "src"
  "cargoRoot"
  "buildAndTestSubdir"
  "cargoLock"
]
