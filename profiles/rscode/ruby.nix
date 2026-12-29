{ pkgs, rscode }:
let
  common = import ./common.nix { inherit pkgs; };
  workspace = import ./workspace.nix { inherit pkgs; name = "ruby"; };
  profile = import ./profile.nix {
    inherit pkgs rscode;
    name = "ruby";
    extensions = common.extensions ++ [ pkgs.vscode-extensions.shopify.ruby-lsp ];
    settings = common.settings // workspace.settings // { launch = workspace.launch; };
    tasksFile = workspace.tasksFile;
    runtimeInputs = with pkgs; [ ruby bundler pkg-config gcc gnumake git ];
    # Match the existing Ruby playground's project-local bundle workflow.
    prepare = ''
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
      jq -e '[.[].identifier.id | ascii_downcase] | index("shopify.ruby-lsp") != null' ${profile.extensionDir}/extensions.json
      jq -e '."rubyLsp.rubyVersionManager".identifier == "none" and ."[ruby]"."editor.defaultFormatter" == "Shopify.ruby-lsp"' ${profile.settings}
      ${pkgs.ruby}/bin/ruby --version
    '';
  };
in profile
