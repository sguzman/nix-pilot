{ pkgs, rscode, nib }:
let
  common = import ./common.nix { inherit pkgs nib; };
  workspace = import ./workspace.nix { inherit pkgs; name = "ruby"; };
  inherit (pkgs) lib;
  nativeLibs = with pkgs; [ openssl zlib libyaml libffi readline sqlite ];
  nativeEnv = ''
    export PKG_CONFIG_PATH="${lib.makeSearchPathOutput "dev" "lib/pkgconfig" nativeLibs}:${lib.makeSearchPathOutput "dev" "share/pkgconfig" nativeLibs}:''${PKG_CONFIG_PATH:-}"
    export CPATH="${lib.makeSearchPathOutput "dev" "include" nativeLibs}''${CPATH:+:$CPATH}"
    export LIBRARY_PATH="${lib.concatMapStringsSep ":" (p: "${lib.getLib p}/lib") nativeLibs}''${LIBRARY_PATH:+:$LIBRARY_PATH}"
    export NIX_CFLAGS_COMPILE="${lib.concatMapStringsSep " " (p: "-I${lib.getDev p}/include") nativeLibs} ''${NIX_CFLAGS_COMPILE:-}"
    export NIX_LDFLAGS="${lib.concatMapStringsSep " " (p: "-L${lib.getLib p}/lib -rpath ${lib.getLib p}/lib") nativeLibs} ''${NIX_LDFLAGS:-}"
  '';
  profile = import ./profile.nix {
    inherit pkgs rscode;
    name = "ruby";
    extensions = common.extensions ++ [ pkgs.vscode-extensions.shopify.ruby-lsp ];
    settings = common.settings // workspace.settings;
    workspaceDir = workspace.directory;
    runtimeInputs = (with pkgs; [ ruby bundler bundix pkg-config gcc gnumake git alejandra nib.server common.taplo ]) ++ nativeLibs;
    # Match the existing Ruby playground's project-local bundle workflow.
    prepare = ''
      # Supply the compiler and pkg-config paths that a Nix dev shell provides.
      ${nativeEnv}
      project=""
      if [[ "$#" -eq 0 ]]; then
        project="$PWD"
      elif [[ "$#" -eq 1 && -d "$1" ]]; then
        project="$(realpath "$1")"
      fi
      if [[ -n "$project" && -f "$project/Gemfile" ]]; then
        export GEM_HOME="$project/.gem"
        export BUNDLE_PATH="$project/vendor/bundle"
        export PATH="$GEM_HOME/bin:$PATH"
        (
          cd "$project"
          if ! bundle check; then bundle install; fi
        )
      fi
    '';
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      ${nativeEnv}
      export PATH="${lib.makeBinPath [ pkgs.gcc pkgs.pkg-config ]}:$PATH"
      printf '#include <stdio.h>\n#include <openssl/ssl.h>\n#include <zlib.h>\n#include <yaml.h>\n#include <ffi.h>\n#include <readline/readline.h>\n#include <sqlite3.h>\n' | gcc -x c -fsyntax-only -
      jq -e '[.[].identifier.id | ascii_downcase] | index("shopify.ruby-lsp") != null' ${profile.extensionDir}/extensions.json
      jq -e '."rubyLsp.rubyVersionManager".identifier == "none" and ."[ruby]"."editor.defaultFormatter" == "Shopify.ruby-lsp"' ${profile.settings}
      ${pkgs.ruby}/bin/ruby --version
    '';
  };
in profile
