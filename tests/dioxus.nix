{
  pkgs,
  workers,
  dioxus,
}:
let
  workspace = ./dioxus;
  tools = {
    inherit pkgs;
    lockFile = workspace + "/Cargo.lock";
  };
  frontend = (dioxus.lib.platformFromCargoLock tools).buildDioxusBundle (
    dioxus.lib.projectArgs {
      inherit workspace;
      root = workspace + "/frontend";
      fullstack = false;
    }
  );
  backend = (workers.lib.platformFromCargoLock tools).buildWorker (
    workers.lib.projectArgs {
      inherit workspace;
      root = workspace + "/backend";
    }
  );
  dioxusApp = pkgs.runCommand "dioxus-worker" { allowedReferences = [ ]; } ''
    mkdir "$out"
    cp -R ${frontend}/public "$out/public"
    cp -R ${backend} "$out/worker"
    cp ${workspace}/wrangler.toml "$out/"
  '';
  # Wrangler writes .wrangler next to the config. Run against a writable copy.
  checkApp =
    name: env: script:
    pkgs.runCommand name
      (
        {
          WRANGLER_SEND_METRICS = "false";
          SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        }
        // env
      )
      ''
        export HOME="$TMPDIR"
        cp -R ${dioxusApp} app
        chmod -R u+w app
        cd app
        ${script}
        touch "$out"
      '';
in
{
  inherit dioxusApp;
  dioxusDeploy = checkApp "check-dioxus-deploy" { } ''
    ${pkgs.wrangler}/bin/wrangler deploy --dry-run --outdir ../upload
    test -s ../upload/index.js
    test -s ../upload/*-index_bg.wasm
  '';
}
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  dioxusBrowser =
    checkApp "check-dioxus-browser"
      {
        CLOUDFLARE_CF_FETCH_ENABLED = "false";
        FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
        PLAYWRIGHT_BROWSERS_PATH = pkgs.playwright-driver.browsers.override {
          withChromiumHeadlessShell = true;
          withChromium = false;
          withFirefox = false;
          withWebkit = false;
          withFfmpeg = false;
        };
      }
      ''
        timeout 90 ${pkgs.nodejs}/bin/node ${./browser.cjs} ${pkgs.wrangler}/lib ${pkgs.playwright-driver}
      '';
}
