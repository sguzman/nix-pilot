# Mesa/Vulkan runtime for RSCode on non-NixOS Linux.
# Adapted from nixGL's nixVulkanMesa and nixGLMesa (MIT).
# See licenses/nixGL-MIT.txt.
{ pkgs }:
let
  inherit (pkgs) lib;
  mesa = pkgs.mesa;
  icds = pkgs.runCommand "rscode-mesa-icds" { } ''
    mkdir -p "$out"
    : > "$out/all"
    : > "$out/amd"
    shopt -s nullglob
    files=(${mesa}/share/vulkan/icd.d/*.json)
    for file in "''${files[@]}"; do
      printf '%s\n' "$file" >> "$out/all"
      case "''${file##*/}" in
        *radeon*) printf '%s\n' "$file" >> "$out/amd" ;;
      esac
    done
    test -s "$out/all"
    test -s "$out/amd"
  '';
  glx = pkgs.runCommand "rscode-mesa-glx" { } ''
    mkdir -p "$out/lib"
    ln -s ${mesa}/lib/libGLX_mesa.so.0 "$out/lib/libGLX_indirect.so.0"
  '';
  libraryPath = lib.makeLibraryPath (with pkgs; [
    mesa vulkan-loader libglvnd libdrm wayland libx11 libxcb
    libxshmfence zlib stdenv.cc.cc.lib
  ]) + ":${glx}/lib";
  wrapper = pkgs.writeShellApplication {
    name = "rscode-graphics";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [[ "$#" -eq 0 ]]; then
        echo "Usage: rscode-graphics PROGRAM [ARG ...]" >&2
        exit 2
      fi
      mode="''${RSCODE_GPU_WRAPPER:-auto}"
      if [[ "$mode" == auto ]]; then
        if [[ -d /run/opengl-driver ]]; then mode=none; else mode=mesa; fi
      fi
      case "$mode" in
        none) exec "$@" ;;
        mesa) ;;
        *) echo "RSCODE_GPU_WRAPPER must be auto, mesa, or none for this wrapper." >&2; exit 2 ;;
      esac

      # Prefer RADV when an AMD render node exists. This avoids selecting a
      # separate NVIDIA GPU on hybrid systems. An explicit ICD takes priority.
      amd=false
      for vendor in /sys/class/drm/renderD*/device/vendor; do
        if [[ -r "$vendor" ]]; then
          IFS= read -r id < "$vendor" || true
          if [[ "''${id:-}" == 0x1002 ]]; then amd=true; break; fi
        fi
      done
      if [[ -n "''${RSCODE_MESA_ICD:-}" ]]; then
        if [[ ! -r "$RSCODE_MESA_ICD" ]]; then
          echo "Cannot read RSCODE_MESA_ICD: $RSCODE_MESA_ICD" >&2
          exit 1
        fi
        drivers="$RSCODE_MESA_ICD"
      elif [[ "$amd" == true ]]; then
        drivers="$(paste -sd: ${icds}/amd)"
      else
        drivers="$(paste -sd: ${icds}/all)"
      fi
      export VK_DRIVER_FILES="$drivers"
      export VK_ICD_FILENAMES="$drivers"
      export LD_LIBRARY_PATH="${libraryPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export LIBGL_DRIVERS_PATH="${mesa}/lib/dri"
      if [[ -f ${mesa}/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
        export __EGL_VENDOR_LIBRARY_FILENAMES="${mesa}/share/glvnd/egl_vendor.d/50_mesa.json''${__EGL_VENDOR_LIBRARY_FILENAMES:+:$__EGL_VENDOR_LIBRARY_FILENAMES}"
      fi
      if [[ "''${RSCODE_GRAPHICS_DEBUG:-0}" == 1 ]]; then
        export VK_LOADER_DEBUG=error,warn
        export RUST_LOG="''${RUST_LOG:-wgpu_core=warn,wgpu_hal=warn}"
      fi
      echo "RSCode graphics: Mesa Vulkan ($drivers)" >&2
      exec "$@"
    '';
  };
  check = pkgs.runCommand "rscode-graphics-check" { } ''
    export RSCODE_GPU_WRAPPER=mesa
    unset RSCODE_MESA_ICD
    ${wrapper}/bin/rscode-graphics ${pkgs.bash}/bin/bash -eu -c '
      test -n "$VK_DRIVER_FILES"
      test "$VK_DRIVER_FILES" = "$VK_ICD_FILENAMES"
      test -n "$LD_LIBRARY_PATH"
      IFS=: read -ra files <<< "$VK_DRIVER_FILES"
      for file in "''${files[@]}"; do test -r "$file"; done
    '
    read -r amd < ${icds}/amd
    RSCODE_MESA_ICD="$amd" ${wrapper}/bin/rscode-graphics ${pkgs.bash}/bin/bash -eu -c '
      test "$VK_DRIVER_FILES" = "$RSCODE_MESA_ICD"
    '
    RSCODE_MESA_ICD="$amd" ${wrapper}/bin/rscode-graphics ${pkgs.python3}/bin/python3 - <<'PY'
    import ctypes
    import json
    import os
    from pathlib import Path

    ctypes.CDLL("libvulkan.so.1")
    manifest = Path(os.environ["VK_DRIVER_FILES"])
    driver = json.loads(manifest.read_text())["ICD"]["library_path"]
    if "/" in driver and not os.path.isabs(driver):
        driver = str(manifest.parent / driver)
    ctypes.CDLL(driver)
    PY
    RSCODE_GPU_WRAPPER=none ${wrapper}/bin/rscode-graphics ${pkgs.bash}/bin/bash -eu -c 'test -z "''${RSCODE_MESA_ICD:-}"'
    touch "$out"
  '';
in {
  inherit wrapper check;
}
