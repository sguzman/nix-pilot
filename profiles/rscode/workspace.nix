# The original basics workspace settings, tasks and debugger configurations.
{ pkgs, name }:
let
  inherit (pkgs) lib;
  dir = ./workspaces + "/${name}/.vscode";
  read = file: builtins.fromJSON (builtins.readFile (dir + "/${file}.json"));
  recommendations = (read "extensions").recommendations;
in {
  settings = read "settings";
  launch = read "launch";
  tasksFile = pkgs.writeText "rscode-${name}-tasks.json" (builtins.readFile (dir + "/tasks.json"));
  checkExtensions = extensionDir: lib.concatMapStringsSep "\n" (id: ''
    jq -e --arg id ${lib.escapeShellArg (lib.toLower id)} 'any(.[].identifier.id; ascii_downcase == $id)' ${extensionDir}/extensions.json
  '') recommendations;
}
