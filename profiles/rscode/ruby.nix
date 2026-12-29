{ pkgs, rscode }:
let
  common = import ./common.nix { inherit pkgs; };
  profile = import ./profile.nix {
    inherit pkgs rscode;
    name = "ruby";
    extensions = common.extensions ++ [ pkgs.vscode-extensions.shopify.ruby-lsp ];
    settings = common.settings // {
      "rubyLsp.rubyVersionManager" = { identifier = "none"; };
      "rubyLsp.formatter" = "auto";
      "[ruby]" = {
        "editor.defaultFormatter" = "Shopify.ruby-lsp";
        "editor.formatOnSave" = true;
        "editor.tabSize" = 2;
        "editor.insertSpaces" = true;
      };
      "files.exclude" = {
        "**/.gem" = true;
        "**/.ruby-lsp" = true;
        "**/vendor/bundle" = true;
      };
    };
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
      jq -e '[.[].identifier.id | ascii_downcase] | index("shopify.ruby-lsp") != null' ${profile.extensionDir}/extensions.json
      jq -e '."rubyLsp.rubyVersionManager".identifier == "none" and ."[ruby]"."editor.defaultFormatter" == "Shopify.ruby-lsp"' ${profile.settings}
      ${pkgs.ruby}/bin/ruby --version
    '';
  };
in profile
