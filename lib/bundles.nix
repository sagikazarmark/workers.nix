{ lib, runCommand }:
let
  # Each destination owns its whole subtree. Never merge directories or let
  # the order of the copies decide which file ships.
  checkDestinations =
    names:
    let
      validPart = part: part != "" && part != "." && part != "..";
      valid = name: lib.all validPart (lib.splitString "/" name);
      invalid = lib.findFirst (name: !valid name) null names;
      byName = builtins.groupBy lib.id names;
      hasParent =
        name:
        let
          parent = builtins.dirOf name;
        in
        parent != "." && (byName ? ${parent} || hasParent parent);
      overlaps = name: builtins.length byName.${name} > 1 || hasParent name;
      conflict = lib.findFirst overlaps null names;
    in
    assert lib.assertMsg (invalid == null) "workers.nix: invalid relative destination '${invalid}'";
    assert lib.assertMsg (conflict == null) "workers.nix: conflicting destination '${conflict}'";
    true;

  assembleDirectory =
    {
      pname,
      version,
      files,
      directories,
      reserved ? [ ],
      install ? "",
    }:
    assert checkDestinations (reserved ++ builtins.attrNames directories ++ builtins.attrNames files);
    runCommand "${pname}-${version}"
      {
        inherit pname version;
        allowedReferences = [ ];
      }
      ''
        mkdir "$out"
        ${install}
        ${lib.concatMapAttrsStringSep "\n" (name: source: ''
          src=${lib.escapeShellArg "${source}"}
          dst="$out"/${lib.escapeShellArg name}
          ${lib.optionalString (directories ? ${name}) ''
            if [[ ! -d "$src" ]]; then
              echo "workers.nix: expected a directory at $src for $dst" >&2
              exit 1
            fi
          ''}
          mkdir -p "''${dst%/*}"
          cp -RL -- "$src" "$dst"
        '') (directories // files)}
      '';
in
{
  buildWorkerBundle =
    {
      worker,
      pname ? "${worker.pname or "worker"}-bundle",
      version ? worker.version or "0",
      assets ? null,
      assetsDir ? "public",
      files ? { },
    }:
    assembleDirectory {
      inherit pname version files;
      directories = lib.optionalAttrs (assets != null) { ${assetsDir} = assets; };
      reserved = [
        "index.js"
        "index_bg.js"
        "index_bg.wasm"
        "snippets"
        "worker"
      ];
      # worker-build's default shim is only for backwards compatibility.
      # In the legacy layout index.js imports it and the Wasm lives beside it.
      install = ''
        worker=${lib.escapeShellArg "${worker}"}
        test -s "$worker/index.js"
        cp -L "$worker/index.js" "$out/"
        if [[ -s "$worker/index_bg.wasm" ]]; then
          cp -L "$worker/index_bg.wasm" "$out/"
          # Since worker-build 0.10 Wrangler bundles these imports at deploy time.
          if [[ -f "$worker/index_bg.js" ]]; then
            cp -L "$worker/index_bg.js" "$out/"
          fi
          if [[ -d "$worker/snippets" ]]; then
            cp -RL "$worker/snippets" "$out/"
          fi
        else
          test -s "$worker/worker/shim.mjs"
          test -s "$worker/worker/index.wasm"
          mkdir "$out/worker"
          cp -L "$worker"/worker/{shim.mjs,index.wasm} "$out/worker/"
        fi
      '';
    };

  buildWorkerDeployment =
    {
      bundles,
      pname ? "worker-deployment",
      version ? "0",
      files ? { },
    }:
    assert lib.assertMsg (bundles != { }) "workers.nix: a deployment needs at least one bundle";
    assembleDirectory {
      inherit pname version files;
      directories = bundles;
    };
}
