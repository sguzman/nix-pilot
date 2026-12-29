# Link a Nix-managed profile file without replacing user-managed files.
link_user_file() {
  local source_file="$1" target="$2"
  if [[ -L "$target" ]]; then
    case "$(readlink "$target")" in
      /nix/store/*) ;;
      *) echo "Refusing to replace non-Nix link: $target" >&2; return 1 ;;
    esac
  elif [[ -e "$target" ]]; then
    echo "Refusing to replace existing file: $target" >&2
    return 1
  fi
  ln -sfnT "$source_file" "$target"
}

# Remove only the task link installed by the earlier nix-pilot launcher.
remove_legacy_tasks() {
  local target="$1" profile="$2" link
  if [[ -L "$target" ]]; then
    link="$(readlink "$target")"
    if [[ "$link" == /nix/store/*-rscode-"$profile"-tasks.json ]]; then
      rm -- "$target"
    fi
  fi
}
