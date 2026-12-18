# Adapted from sguzman/python-basics. Print only the wrapper store path to stdout.
prepare_nvidia_wrapper() (
  set -euo pipefail
  local cache="$1" version="$2" jq="$3" flock="$4"
  local driver_name driver_root hash_file candidate source_path info hash_tmp wrapper
  local RSCODE_NVIDIA_HASH=""

  if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    echo "Invalid NVIDIA driver version: $version" >&2
    exit 1
  fi

  mkdir -p "$cache"
  # Serialize cache initialization when two editor launches overlap.
  exec 9>"$cache/lock"
  "$flock" 9

  driver_name="NVIDIA-Linux-x86_64-$version.run"
  driver_root="$cache/driver-$version"
  hash_file="$cache/driver-$version.sha256"

  if [[ ! -L "$driver_root" || ! -f "$driver_root" ]] ||
    ! nix-store --check-validity "$(readlink -f "$driver_root")" >/dev/null 2>&1; then
    if [[ -L "$driver_root" ]]; then
      rm "$driver_root"
    elif [[ -e "$driver_root" ]]; then
      echo "Cannot replace non-symlink cache entry: $driver_root" >&2
      exit 1
    fi
    source_path=""
    # Reuse the installer downloaded by older versions of the launcher.
    for candidate in "${NIX_STORE_DIR:-/nix/store}"/*-"$driver_name"; do
      if [[ -f "$candidate" ]] && nix-store --check-validity "$candidate" >/dev/null 2>&1; then
        source_path="$candidate"
        break
      fi
    done
    if [[ -z "$source_path" ]]; then
      echo "Fetching NVIDIA installer for driver $version (once per version)." >&2
      info="$(nix store prefetch-file --json --hash-type sha256 \
        "https://download.nvidia.com/XFree86/Linux-x86_64/$version/$driver_name")"
      source_path="$(printf '%s' "$info" | "$jq" -er .storePath)"
    fi
    nix-store --add-root "$driver_root" --realise "$source_path" >/dev/null
    rm -f "$hash_file"
  fi

  if [[ -f "$hash_file" ]]; then
    IFS= read -r RSCODE_NVIDIA_HASH < "$hash_file" || true
  fi
  if [[ ! "${RSCODE_NVIDIA_HASH:-}" =~ ^sha256-[A-Za-z0-9+/]{43}=$ ]]; then
    hash_tmp="$(mktemp "$cache/.hash.XXXXXX")"
    nix hash file --type sha256 --sri "$driver_root" > "$hash_tmp"
    mv "$hash_tmp" "$hash_file"
    IFS= read -r RSCODE_NVIDIA_HASH < "$hash_file"
  fi
  if [[ ! "$RSCODE_NVIDIA_HASH" =~ ^sha256-[A-Za-z0-9+/]{43}=$ ]]; then
    echo "Invalid cached NVIDIA installer hash: $hash_file" >&2
    exit 1
  fi
  export RSCODE_NVIDIA_HASH="$RSCODE_NVIDIA_HASH"
  export RSCODE_NVIDIA_VERSION="$version"

  # Reuse the rooted wrapper without reevaluating nixGL on every launch.
  if [[ -L "$cache/wrapper-$version" && -x "$cache/wrapper-$version/bin/nixVulkanNvidia-$version" ]] &&
    nix-store --check-validity "$(readlink -f "$cache/wrapper-$version")" >/dev/null 2>&1; then
    printf '%s\n' "$(readlink -f "$cache/wrapper-$version")"
    exit 0
  fi

  # Keep the wrapper and the installer alive across Nix garbage collections.
  wrapper="$(nix build --impure --out-link "$cache/wrapper-$version" --print-out-paths --expr '
    let
      gl = builtins.getFlake "github:nix-community/nixGL/4306ae1d15adf3d386f1462b330d4f2648404711";
      pkgs = import gl.inputs.nixpkgs {
        system = builtins.currentSystem;
        config.allowUnfree = true;
      };
      wrappers = import (gl.outPath + "/default.nix") {
        inherit pkgs;
        nvidiaVersion = builtins.getEnv "RSCODE_NVIDIA_VERSION";
        nvidiaHash = builtins.getEnv "RSCODE_NVIDIA_HASH";
        enable32bits = false;
        enableIntelX86Extensions = false;
      };
    in wrappers.nixVulkanNvidia
  ')"
  printf '%s\n' "$wrapper"
)
