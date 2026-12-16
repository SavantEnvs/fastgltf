#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

DEPS=/opt/toolchains/deps
FUZZ_TARGETS="gltf_fuzzer uri_fuzzer accessor_fuzzer glb_export_fuzzer file_fuzzer options_fuzzer base64_fuzzer"

# Seed a build dir with the pre-fetched simdjson/simdutf amalgamations. cmake/dependencies.cmake
# skips its download when the file already there has the expected sha256, so configure stays offline.
# cp -p (only when different) keeps mtimes stable so a re-run does not recompile simdjson.
seed_deps() {
  local b="$1"
  mkdir -p "$b/simdjson" "$b/simdutf"
  for f in simdjson.h simdjson.cpp; do
    cmp -s "$DEPS/simdjson-5.2.0/src/$f" "$b/simdjson/$f" || cp -p "$DEPS/simdjson-5.2.0/src/$f" "$b/simdjson/$f"
  done
  for f in simdutf.h simdutf.cpp; do
    cmp -s "$DEPS/simdutf-9.3.3/src/$f" "$b/simdutf/$f" || cp -p "$DEPS/simdutf-9.3.3/src/$f" "$b/simdutf/$f"
  done
  chmod u+w "$b"/simdjson/* "$b"/simdutf/*
}

# 1) The library (fastgltf + its bundled simdjson/simdutf) with sanitizers, coverage and DWARF 3.
#    Both build dirs live under build/, which upstream's .gitignore covers (build/*).
B=build/mayhem-fuzz
seed_deps "$B"
FUZZ_CFLAGS="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS -O1"
cmake -S . -B "$B" -G Ninja -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_C_FLAGS="$FUZZ_CFLAGS" -DCMAKE_CXX_FLAGS="$FUZZ_CFLAGS" \
  -DFASTGLTF_ENABLE_TESTS=OFF -DFASTGLTF_ENABLE_FUZZING=OFF -DFASTGLTF_ENABLE_INSTALL=OFF
cmake --build "$B" -j"$MAYHEM_JOBS" --target fastgltf
LIBS="$B/libfastgltf.a $B/libfastgltf_simdjson.a $B/libfastgltf_simdutf.a"

# 2) Every harness twice: libFuzzer binary + run-once standalone reproducer. Upstream's two
#    (tests/fuzz, the ones OSS-Fuzz builds) plus ours in mayhem/harnesses.
HFLAGS="-std=c++20 -Iinclude -DFASTGLTF_USE_64BIT_FLOAT=0 $SANITIZER_FLAGS $DEBUG_FLAGS -O1"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$B/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
for t in $FUZZ_TARGETS; do
  src="mayhem/harnesses/$t.cpp"
  [ -f "$src" ] || src="tests/fuzz/$t.cpp"
  $CXX $HFLAGS -fsanitize=fuzzer-no-link -c "$src" -o "$B/$t.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$B/$t.o" "$B/lsan_off.o" $LIBS -o "/mayhem/$t"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link "$B/standalone_main.o" "$B/$t.o" "$B/lsan_off.o" $LIBS -o "/mayhem/$t-standalone"
done

# 3) Upstream's Catch2 test suite with NORMAL flags (Catch2/glm from the pre-fetched sources, no
#    network). The tests load models from tests/gltf/glTF-Sample-Assets (gitignored upstream; its CI
#    clones it there): point that path at the pinned copy the Dockerfile fetched.
T=build/mayhem-tests
seed_deps "$T"
cmake -S . -B "$T" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_FLAGS="$COVERAGE_FLAGS" -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS" \
  -DFASTGLTF_ENABLE_TESTS=ON -DFASTGLTF_ENABLE_INSTALL=OFF \
  -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
  -DFETCHCONTENT_SOURCE_DIR_CATCH2="$DEPS/catch2-3.16.0/src" \
  -DFETCHCONTENT_SOURCE_DIR_GLM="$DEPS/glm-1.0.1/src"
cmake --build "$T" -j"$MAYHEM_JOBS" --target fastgltf_tests
ASSETS=tests/gltf/glTF-Sample-Assets
# An earlier build.sh left a placeholder directory here; rmdir refuses to drop anything else.
if [ -d "$ASSETS" ] && [ ! -L "$ASSETS" ]; then rm -f "$ASSETS/README.mayhem"; rmdir "$ASSETS"; fi
ln -sfn "$DEPS"/glTF-Sample-Assets-6927e3f720516e33929f0361d564a2c075f4b3d2 "$ASSETS"
