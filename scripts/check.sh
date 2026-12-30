#!/usr/bin/env bash
set -uo pipefail
mode=${1:-cached}
selection=${2:-all}
case "$mode" in cached|all|versions) ;; *) echo "Unknown mode: $mode" >&2; exit 2;; esac
case "$selection" in all|default|rust|cpp|lean|python|lisp|lua|latex|graphics|nvidia|wasm|interop) ;; *) echo "Unknown ecosystem: $selection" >&2; exit 2;; esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
declare -A roots
pass=0 fail=0 miss=0
report() {
  printf '%-5s %s\n' "$1" "$2"
  case "$1" in PASS) ((pass+=1));; FAIL) ((fail+=1));; MISS) ((miss+=1));; esac
}
resolve() {
  local name=$1 path
  if [[ "$mode" == all ]]; then
    if ! rom build ".#$name" -- --out-link "$([[ $name == default ]] && echo result || echo "result-$name")" >&2; then
      report FAIL "$name (build failed)"; return 1
    fi
  fi
  if ! path=$(nix eval --offline --raw ".#packages.x86_64-linux.$name.outPath"); then
    report FAIL "$name (evaluation failed)"; return 1
  fi
  if ! nix-store --check-validity "$path" >/dev/null 2>&1 || [[ ! -d "$path/bin" ]]; then
    report MISS "$name (bundle not cached; run nix run .#$name)"; return 1
  fi
  roots[$name]=$path
}
run_test() {
  local label=$1; shift
  if "$@"; then report PASS "$label"; else report FAIL "$label"; fi
}
version() { local label=$1; shift; local v; if v=$("$@" 2>&1); then printf '%-18s %s\n' "$label" "${v%%$'\n'*}"; else report FAIL "$label version: $v"; fi; }
qlot_version() {
  local v rc=0
  v=$("$1" --version 2>&1) || rc=$?
  if [[ ( "$rc" -eq 0 || "$rc" -eq 255 ) && "$v" =~ ^Qlot\ [0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%-18s %s\n' qlot "$v"
  else
    report FAIL "qlot version (exit $rc): $v"
  fi
}
rust_test() (
  set -e
  cd "$tmp"
  printf 'fn main() { assert_eq!(2+2,4); }\n' > main.rs
  "$1/rustc" main.rs -o rust-smoke
  ./rust-smoke
  mkdir -p cargo-smoke/src
  printf '[package]\nname="pilot-smoke"\nversion="0.1.0"\nedition="2024"\n' > cargo-smoke/Cargo.toml
  printf '#[test] fn smoke() { assert_eq!(2+2,4); }\n' > cargo-smoke/src/lib.rs
  PATH="$1:$PATH" RUSTC="$1/rustc" "$1/cargo" test --offline --manifest-path cargo-smoke/Cargo.toml
)
cpp_test() (
  set -e
  cd "$tmp"
  printf 'int main(void) { return 0; }\n' > smoke.c
  printf '#include <vector>\nint main() { std::vector<int> v{42}; return v[0]!=42; }\n' > smoke.cpp
  "$1/gcc" smoke.c -o gcc-smoke; ./gcc-smoke
  "$1/g++" smoke.cpp -o gxx-smoke; ./gxx-smoke
  "$1/clang" smoke.c -o clang-smoke; ./clang-smoke
  "$1/clang++" smoke.cpp -o clangxx-smoke; ./clangxx-smoke
  "$1/clang" -S -emit-llvm smoke.c -o smoke.ll
  "$1/llvm-as" smoke.ll -o smoke.bc
  mkdir -p cmake-smoke
  printf 'cmake_minimum_required(VERSION 3.20)\nproject(pilot C)\nadd_executable(pilot ../smoke.c)\n' > cmake-smoke/CMakeLists.txt
  "$1/cmake" -S cmake-smoke -B cmake-build -G Ninja -DCMAKE_MAKE_PROGRAM="$1/ninja" -DCMAKE_C_COMPILER="$1/gcc"
  "$1/cmake" --build cmake-build
  ./cmake-build/pilot
)
lean_test() (
  set -e
  cd "$tmp"
  printf 'example : (2 : Nat) + 2 = 4 := by decide\n' > Smoke.lean
  "$1/lean" Smoke.lean
  mkdir -p lake-smoke
  cd lake-smoke
  printf 'import Lake\nopen Lake DSL\npackage smoke\n@[default_target] lean_lib Smoke\n' > lakefile.lean
  cp ../Smoke.lean .
  PATH="$1:$PATH" "$1/lake" build
)
python_test() (
  set -e
  cd "$tmp"
  export MPLBACKEND=Agg MPLCONFIGDIR="$tmp/matplotlib"
  cat > test_python_smoke.py <<'PY'
import numpy as np
import scipy.linalg
import pandas as pd
import sympy as sp
import matplotlib.pyplot as plt
import sklearn
import requests
import IPython

def test_stack():
    assert np.dot([1, 2], [3, 4]) == 11
    assert np.allclose(scipy.linalg.solve([[2., 0.], [0., 4.]], [4., 8.]), [2., 2.])
    assert pd.Series([1, 2, 3]).sum() == 6
    assert sp.factor(sp.Symbol("x")**2 - 1) == (sp.Symbol("x") - 1)*(sp.Symbol("x") + 1)
    plt.plot([1, 2], [3, 4])
    plt.savefig("smoke.png")
    assert sklearn.__version__ and requests.__version__ and IPython.__version__
PY
  "$1/python3" -m pytest -q test_python_smoke.py
  "$1/ruff" check --isolated --select E9 test_python_smoke.py
  "$1/uv" --version
)
python_ffi_test() (
  set -e
  cd "$tmp"
  printf 'int answer(void) { return 42; }\n' > python-ffi.c
  for compiler in gcc clang; do
    "$2/$compiler" -shared -fPIC python-ffi.c -o python-ffi.so
    "$1/python3" -c 'import ctypes; lib=ctypes.CDLL("./python-ffi.so"); lib.answer.restype=ctypes.c_int; assert lib.answer()==42'
  done
)
lisp_test() (
  set -e
  mkdir -p "$tmp/lisp-smoke"
  cd "$tmp/lisp-smoke"
  cat > pilot-smoke.asd <<'LISP'
(asdf:defsystem "pilot-smoke"
  :depends-on ("alexandria" "fiveam" "cffi")
  :components ((:file "pilot-smoke")))
LISP
  cat > pilot-smoke.lisp <<'LISP'
(defpackage :pilot-smoke (:use :cl :fiveam))
(in-package :pilot-smoke)
(defun answer (x)
  (declare (type fixnum x) (optimize (speed 3) (safety 1)))
  (the fixnum (+ x 2)))
(def-suite pilot)
(in-suite pilot)
(test arithmetic
  (is (= 42 (answer 40)))
  (is (equal '(1 2 3) (alexandria:iota 3 :start 1))))
LISP
  "$1/sbcl" --noinform --non-interactive --no-userinit \
    --eval '(require :asdf)' \
    --eval '(asdf:load-asd (truename "pilot-smoke.asd"))' \
    --eval '(asdf:load-system :pilot-smoke)' \
    --eval '(unless (fiveam:run! (quote pilot-smoke::pilot)) (error "FiveAM failed"))' \
    --eval '(asdf:load-system :slynk)'
)
lisp_ffi_test() (
  set -e
  cd "$tmp"
  printf 'int answer(void) { return 42; }\n' > lisp-ffi.c
  for compiler in gcc clang; do
    "$2/$compiler" -shared -fPIC lisp-ffi.c -o lisp-ffi.so
    "$1/sbcl" --noinform --non-interactive --no-userinit \
      --eval '(require :asdf)' \
      --eval '(asdf:load-system :cffi)' \
      --eval '(cffi:load-foreign-library (truename "lisp-ffi.so"))' \
      --eval '(assert (= 42 (cffi:foreign-funcall "answer" :int)))'
  done
)
lua_test() (
  set -e
  mkdir -p "$tmp/lua-smoke"
  cd "$tmp/lua-smoke"
  export PATH="$1:$PATH"
  unset LUA_PATH LUA_CPATH LUA_PATH_5_4 LUA_CPATH_5_4
  "$1/lua" -e 'assert(_VERSION == "Lua 5.4"); assert(require("lfs").attributes(".", "mode") == "directory")'
  "$1/luajit" -e 'assert(jit.version); assert(jit.status()); assert(6 * 7 == 42)'
  printf 'local x=  42\nreturn x\n' > sample.lua
  "$1/stylua" --syntax Lua54 sample.lua
  "$1/stylua" --syntax Lua54 --check sample.lua
  "$1/luac" -p sample.lua
  "$1/lua" -e 'assert(dofile("sample.lua") == 42)'
  cat > smoke_spec.lua <<'LUA'
describe("Nix Pilot Lua", function()
  it("runs formatted code", function()
    assert.are.equal(42, dofile("sample.lua"))
  end)
  it("loads native modules", function()
    assert.are.equal("directory", require("lfs").attributes(".", "mode"))
  end)
end)
LUA
  "$1/busted" smoke_spec.lua
  "$1/luarocks" --version
)
lua_ffi_test() (
  set -e
  cd "$tmp"
  unset LUA_PATH LUA_CPATH
  printf 'int answer(void) { return 42; }\n' > lua-ffi.c
  for compiler in gcc clang; do
    "$2/$compiler" -shared -fPIC lua-ffi.c -o lua-ffi.so
    "$1/luajit" -e 'local ffi = require("ffi"); ffi.cdef("int answer(void);"); local lib = ffi.load("./lua-ffi.so"); assert(lib.answer() == 42)'
  done
)
latex_test() (
  set -e
  mkdir -p "$tmp/latex-smoke"
  cd "$tmp/latex-smoke"
  export PATH="$1:$PATH"
  export TEXMFVAR="$tmp/texmf-var" TEXMFCONFIG="$tmp/texmf-config"
  cat > paper.tex <<'TEX'
\documentclass{article}
\usepackage{amsmath,amsthm,amssymb,mathtools,booktabs,geometry,microtype}
\usepackage{tikz,pgfplots}
\pgfplotsset{compat=1.18}
\usepackage[backend=biber]{biblatex}
\addbibresource{refs.bib}
\usepackage{hyperref}
\usepackage{cleveref}
\newtheorem{theorem}{Theorem}
\begin{document}
\section{Nix Pilot Publication}
\begin{theorem}
  $1+1=2$.
\end{theorem}
\begin{tikzpicture}
  \begin{axis}
    \addplot coordinates {(0,0) (1,1)};
  \end{axis}
\end{tikzpicture}
\par Reference: \cite{pilot}.
\printbibliography
\end{document}
TEX
  cat > refs.bib <<'BIB'
@book{pilot,
  author = {Example, Alice},
  title = {Pilot Reference},
  year = {2026},
  publisher = {Example Press}
}
BIB
  "$1/latexindent" -o formatted.tex paper.tex
  test -s formatted.tex
  "$1/chktex" --version
  "$1/latexmk" -pdf -interaction=nonstopmode -halt-on-error formatted.tex
  test -s formatted.bbl
  test -s formatted.pdf
  "$1/pdfinfo" formatted.pdf
  "$1/pdftotext" formatted.pdf publication.txt
  grep -F 'Pilot Reference' publication.txt
  if grep -E 'Citation.*undefined|There were undefined references' formatted.log; then
    return 1
  fi
  cat > classic.tex <<'TEX'
\documentclass{article}
\begin{document}
Classic bibliography \cite{pilot}.
\bibliographystyle{plain}
\bibliography{refs}
\end{document}
TEX
  "$1/latexmk" -pdf -interaction=nonstopmode -halt-on-error classic.tex
  test -s classic.bbl
  "$1/pdftotext" classic.pdf classic.txt
  grep -Fi 'pilot reference' classic.txt
  cat > unicode.tex <<'TEX'
\documentclass{article}
\usepackage{fontspec,unicode-math}
\setmainfont{Latin Modern Roman}
\begin{document}
Unicode mathematics: $\int_0^1 x\,dx = \frac12$.
\end{document}
TEX
  for engine in lualatex xelatex; do
    "$1/$engine" -interaction=nonstopmode -halt-on-error -jobname="$engine-smoke" unicode.tex
    test -s "$engine-smoke.pdf"
    "$1/pdfinfo" "$engine-smoke.pdf"
  done
)
graphics_test() (
  set -e
  mkdir -p "$tmp/graphics-smoke"
  cd "$tmp/graphics-smoke"
  export XDG_RUNTIME_DIR="$tmp/graphics-runtime"
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  cat > smoke.vert <<'GLSL'
#version 450
void main() {
    gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
}
GLSL
  "$1/glslang" -V smoke.vert -o glslang.spv
  "$1/glslc" smoke.vert -o shaderc.spv
  for shader in glslang.spv shaderc.spv; do
    "$1/spirv-val" "$shader"
    "$1/spirv-dis" "$shader" -o "$shader.txt"
    grep -F OpEntryPoint "$shader.txt"
  done
  "$1/spirv-opt" -O shaderc.spv -o optimized.spv
  "$1/spirv-val" optimized.spv
  "$1/nix-pilot-graphics-env" "$1/vulkaninfo" --summary > vulkan.txt 2>&1 || { cat vulkan.txt; exit 1; }
  cat vulkan.txt
  grep -Ei 'llvmpipe|lavapipe' vulkan.txt
)
nvidia_test() (
  set -e
  mkdir -p "$tmp/nvidia-smoke"
  cd "$tmp/nvidia-smoke"
  cat > smoke.cu <<'CUDA'
#include <cuda_runtime.h>
extern "C" __global__ void pilot(int *out) {
    *out = 42;
}
CUDA
  "$1/nix-pilot-nvcc" -arch=sm_86 --cubin smoke.cu -o smoke.cubin
  test -s smoke.cubin
  "$1/nvdisasm" smoke.cubin > smoke.sass
  grep -F pilot smoke.sass
  "$1/cuobjdump" --dump-elf smoke.cubin > smoke.elf.txt
  test -s smoke.elf.txt
  # Host driver discovery is diagnostic only; do not launch GPU kernels.
  if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi --query-gpu=name,driver_version --format=csv,noheader || echo "NOTE: host NVIDIA driver query failed"
  else
    echo "NOTE: host nvidia-smi unavailable"
  fi
)
wasm_test() (
  set -e
  mkdir -p "$tmp/wasm-smoke"
  cd "$tmp/wasm-smoke"
  export PATH="$1:$PATH"
  cat > smoke.rs <<'RUST'
#[unsafe(no_mangle)]
pub extern "C" fn answer() -> i32 { 42 }
RUST
  "$1/rustc" --edition=2024 --target wasm32-unknown-unknown --crate-type cdylib -C opt-level=2 smoke.rs -o rust.wasm
  cat > smoke.c <<'C'
int answer(void) { return 42; }
C
  cat > smoke.cpp <<'CPP'
extern "C" int answer() { return 42; }
CPP
  "$1/clang" --target=wasm32-unknown-unknown -nostdlib -fuse-ld="$1/wasm-ld" -Wl,--no-entry -Wl,--export=answer smoke.c -o c.wasm
  "$1/clang++" --target=wasm32-unknown-unknown -nostdlib -fuse-ld="$1/wasm-ld" -Wl,--no-entry -Wl,--export=answer smoke.cpp -o cpp.wasm
  cat > smoke.wat <<'WAT'
(module (func (export "answer") (result i32) i32.const 42))
WAT
  "$1/wat2wasm" smoke.wat -o wat.wasm
  for module in rust c cpp wat; do
    "$1/wasm-tools" validate "$module.wasm"
    "$1/wasm-opt" -O2 "$module.wasm" -o "$module-opt.wasm"
    "$1/wasm-tools" validate "$module-opt.wasm"
    "$1/wasmtime" run --invoke answer "$module-opt.wasm" > "$module.txt"
    grep -x '42' "$module.txt"
  done
  "$1/wasm2wat" wat.wasm -o roundtrip.wat
  "$1/wat2wasm" roundtrip.wat -o roundtrip.wasm
  "$1/wasm-tools" validate roundtrip.wasm
  cat > wasi.c <<'C'
#include <stdio.h>
int main(void) { puts("wasi-ok"); return 0; }
C
  "$1/nix-pilot-wasi-clang" wasi.c -o wasi.wasm
  "$1/wasm-tools" validate wasi.wasm
  "$1/wasmtime" run wasi.wasm > wasi.txt
  grep -x wasi-ok wasi.txt
)
interop_test() (
  set -e
  cd "$tmp"
  printf 'int answer(void) { return 42; }\n' > ffi.c
  printf 'extern "C" int answer(void) { return 42; }\n' > ffi.cpp
  printf 'unsafe extern "C" { fn answer() -> i32; }\nfn main() { assert_eq!(unsafe { answer() },42); }\n' > ffi.rs
  for compiler in gcc clang g++ clang++; do
    case "$compiler" in *++) source=ffi.cpp;; *) source=ffi.c;; esac
    "$2/$compiler" -c "$source" -o ffi.o
    "$1/rustc" --edition=2024 -C "linker=$2/gcc" -C link-arg=ffi.o ffi.rs -o ffi-smoke
    ./ffi-smoke
  done
)
printf 'NIX PILOT — %s\n' "$mode"
for name in default rust cpp lean python lisp lua latex graphics nvidia wasm; do
  if [[ "$selection" != all && "$selection" != "$name" && ! ( "$selection" == interop && ( "$name" == rust || "$name" == cpp || "$name" == python || "$name" == lisp || "$name" == lua ) ) ]]; then continue; fi
  if ! resolve "$name"; then continue; fi
  bin="${roots[$name]}/bin"
  case "$name" in
    default) version rom "$bin/rom" --version;;
    rust) version rustc "$bin/rustc" --version; version cargo "$bin/cargo" --version; version rustfmt "$bin/rustfmt" --version; version clippy "$bin/cargo-clippy" --version; version rust-analyzer "$bin/rust-analyzer" --version;;
    cpp) for t in gcc g++ clang clang++ llvm-as cmake ninja gdb lldb mold; do version "$t" "$bin/$t" --version; done;;
    wasm) for t in wasmtime wasm-opt wat2wasm wasm-tools wasm-pack; do version "$t" "$bin/$t" --version; done;;
    nvidia) for t in nvcc cuobjdump nvdisasm nvtop; do version "$t" "$bin/$t" --version; done;;
    graphics) version glslang "$bin/glslang" --version; version glslc "$bin/glslc" --version; version spirv-val "$bin/spirv-val" --version; for t in raylib glfw3 sdl3 vulkan egl gl; do version "$t" "$bin/nix-pilot-graphics-env" "$bin/pkg-config" --modversion "$t"; done;;
    latex) for t in pdflatex lualatex xelatex latexmk bibtex biber latexindent chktex; do version "$t" "$bin/$t" --version; done; version pdfinfo "$bin/pdfinfo" -v;;
    lua) version lua "$bin/lua" -v; version luajit "$bin/luajit" -v; version luarocks "$bin/luarocks" --version; version busted "$bin/busted" --version; version stylua "$bin/stylua" --version;;
    lisp) version sbcl "$bin/sbcl" --version; qlot_version "$bin/qlot"; version asdf "$bin/sbcl" --noinform --non-interactive --no-userinit --eval '(require :asdf)' --eval '(format t "~a~%" (asdf:asdf-version))';;
    python) version python "$bin/python3" --version; version pip "$bin/python3" -m pip --version; version uv "$bin/uv" --version; version ruff "$bin/ruff" --version;;
    lean) version lean "$bin/lean" --version; version lake "$bin/lake" --version; version elan "$bin/elan" --version;;
  esac
  if [[ "$mode" == versions || "$selection" == interop ]]; then continue; fi
  case "$name" in
    default) run_test general "$bin/rom" --version;;
    rust) (rust_test "$bin"); if [[ $? == 0 ]]; then report PASS "Rust compile + Cargo test"; else report FAIL "Rust compile + Cargo test"; fi;;
    cpp) (cpp_test "$bin"); if [[ $? == 0 ]]; then report PASS "GCC + Clang + LLVM + CMake"; else report FAIL "GCC + Clang + LLVM + CMake"; fi;;
    wasm) (wasm_test "$bin"); if [[ $? == 0 ]]; then report PASS "WebAssembly Rust + C/C++ + WASI + validation + execution"; else report FAIL "WebAssembly Rust + C/C++ + WASI + validation + execution"; fi;;
    nvidia) (nvidia_test "$bin"); if [[ $? == 0 ]]; then report PASS "CUDA SM86 compilation + binary inspection"; else report FAIL "CUDA SM86 compilation + binary inspection"; fi;;
    graphics) (graphics_test "$bin"); if [[ $? == 0 ]]; then report PASS "Graphics shaders + SPIR-V + software Vulkan"; else report FAIL "Graphics shaders + SPIR-V + software Vulkan"; fi;;
    latex) (latex_test "$bin"); if [[ $? == 0 ]]; then report PASS "LaTeX engines + bibliography + formatting + PDF inspection"; else report FAIL "LaTeX engines + bibliography + formatting + PDF inspection"; fi;;
    lua) (lua_test "$bin"); if [[ $? == 0 ]]; then report PASS "Lua + LuaJIT + Busted + StyLua"; else report FAIL "Lua + LuaJIT + Busted + StyLua"; fi;;
    lisp) (lisp_test "$bin"); if [[ $? == 0 ]]; then report PASS "SBCL + ASDF + FiveAM + Slynk"; else report FAIL "SBCL + ASDF + FiveAM + Slynk"; fi;;
    python) (python_test "$bin"); if [[ $? == 0 ]]; then report PASS "Python scientific stack + pytest + Ruff"; else report FAIL "Python scientific stack + pytest + Ruff"; fi;;
    lean) (lean_test "$bin"); if [[ $? == 0 ]]; then report PASS "Lean theorem + Lake build"; else report FAIL "Lean theorem + Lake build"; fi;;
  esac
done
if [[ "$mode" != versions && ( "$selection" == all || "$selection" == interop ) ]]; then
  if [[ -n "${roots[rust]:-}" && -n "${roots[cpp]:-}" ]]; then
    (interop_test "${roots[rust]}/bin" "${roots[cpp]}/bin"); if [[ $? == 0 ]]; then report PASS "Rust / C / C++ interoperability"; else report FAIL "Rust / C / C++ interoperability"; fi
  else report MISS "Interoperability (Rust or C/C++ missing)"; fi
  if [[ -n "${roots[python]:-}" && -n "${roots[cpp]:-}" ]]; then
    (python_ffi_test "${roots[python]}/bin" "${roots[cpp]}/bin"); if [[ $? == 0 ]]; then report PASS "Python / C interoperability"; else report FAIL "Python / C interoperability"; fi
  else report MISS "Interoperability (Python or C/C++ missing)"; fi
  if [[ -n "${roots[lisp]:-}" && -n "${roots[cpp]:-}" ]]; then
    (lisp_ffi_test "${roots[lisp]}/bin" "${roots[cpp]}/bin"); if [[ $? == 0 ]]; then report PASS "Common Lisp / C interoperability"; else report FAIL "Common Lisp / C interoperability"; fi
  else report MISS "Interoperability (Common Lisp or C/C++ missing)"; fi
  if [[ -n "${roots[lua]:-}" && -n "${roots[cpp]:-}" ]]; then
    (lua_ffi_test "${roots[lua]}/bin" "${roots[cpp]}/bin"); if [[ $? == 0 ]]; then report PASS "LuaJIT / C interoperability"; else report FAIL "LuaJIT / C interoperability"; fi
  else report MISS "Interoperability (Lua or C/C++ missing)"; fi
fi
printf 'PARK  Mathlib (explicit opt-in only)\n'
printf '\n%d passed · %d failed · %d missing · 1 parked\n' "$pass" "$fail" "$miss"
((fail == 0))
