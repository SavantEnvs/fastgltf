# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form, PREFERRED) — builds ON TOP of the org C/C++ base
# image (ghcr.io/savantenvs/base). The base already provides debian + clang/llvm +
# libFuzzer/afl++ + the identities + the build-contract ENV, so this only adds the
# per-commit build (built on top of the prebuilt base, rather than building the toolchain in-image).
#
# Build (from the repo root):
#   DOCKER_BUILDKIT=1 docker build -f mayhem/Dockerfile \
#       --build-arg COMMIT=$(git rev-parse HEAD) \
#       [--build-arg SOURCE_DATE_EPOCH=$(date +%s)] \
#       -t mytag .

# The org base, pinned to a fixed DATE-tagged base (YYYYMMDD; shared by all integrations
# minted against it). Use the current dated tag; pin by digest in production: ...base@sha256:<digest>.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an
# empty value breaks clang ("must be a non-negative decimal integer") both here and for
# any in-image rebuild. build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# To change it for a build (e.g. ASan-only, or add MSan): --build-arg SANITIZER_FLAGS="...".
# Declare it WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to
# build.sh when not passed, and an explicit --build-arg overrides it. (An empty default — `=` —
# would instead shadow the base ENV and silently wipe the sanitizers.)
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build to measure how much of the project
# the suite exercises — --build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping".
# Empty by default (no effect on the normal oracle build); build.sh appends it to the test build only.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset: --build-arg MAYHEM_JOBS=8
ARG MAYHEM_JOBS=

# If mayhem/build.sh needs EXTRA apt packages, install them as root before the build
# (re-pin to SOURCE_DATE_EPOCH first for reproducibility — repro-sources-list.sh ships
# in the base):
#   USER root
#   RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
#       apt-get update && apt-get install -yq --no-install-recommends <pkgs> \
#    && rm -rf /var/lib/apt/lists/*
#   USER mayhem

# Anything the upstream build would download, or a library apt lacks or ships at the wrong version, is
# built once from pinned source into a static prefix under /opt/toolchains/deps/<name>-<version>/
# (root-owned, world-readable, no .so); build.sh just points at it, e.g. via PKG_CONFIG_PATH
# (SPEC §6.2 item 19). The source stays in $d/src and the build runs out of tree with -gdwarf-3, so
# backtraces show /opt/toolchains/deps/... paths and the harness binary stays DWARF <= 3. Example:
#   USER root
#   ARG JANSSON_VER=2.14.1
#   ARG JANSSON_SHA256=<sha256 of the tarball>
#   RUN d=/opt/toolchains/deps/jansson-${JANSSON_VER} && mkdir -p "$d/src" /tmp/dep-build \
#    && curl -fsSL -o /tmp/dep.tgz \
#         https://github.com/akheron/jansson/releases/download/v${JANSSON_VER}/jansson-${JANSSON_VER}.tar.gz \
#    && echo "${JANSSON_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
#    && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" && cd /tmp/dep-build \
#    && "$d/src/configure" --prefix="$d" --disable-shared --enable-static CFLAGS="-O2 -g -gdwarf-3" \
#    && make -j"$(nproc)" install \
#    && cd / && rm -rf /tmp/dep-build /tmp/dep.tgz && chmod -R a+rX "$d"
#   USER mayhem

# fastgltf's CMake downloads the simdjson/simdutf amalgamations at configure time, and its test
# suite FetchContent-clones Catch2 and glm. All four are fetched once here from pinned releases
# (sha256-checked; the simdjson/simdutf hashes are the ones cmake/dependencies.cmake expects) into
# /opt/toolchains/deps/<name>-<version>/src, so build.sh configures fully offline (SPEC §6.2 item 19).
USER root
RUN set -eux; D=/opt/toolchains/deps; \
    fetch() { curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors -o "$1" "$2"; echo "$3  $1" | sha256sum -c -; }; \
    mkdir -p $D/simdjson-5.2.0/src $D/simdutf-9.3.3/src $D/catch2-3.16.0/src $D/glm-1.0.1/src; \
    fetch $D/simdjson-5.2.0/src/simdjson.h https://github.com/simdjson/simdjson/releases/download/v5.2.0/simdjson.h 93317d8470f0e1f7bbb17a268b400838fd91372822c7b44740be3207b0f58bd5; \
    fetch $D/simdjson-5.2.0/src/simdjson.cpp https://github.com/simdjson/simdjson/releases/download/v5.2.0/simdjson.cpp 44d9c6d24915f8f7f90f33fe1cd87b8f4f3f61533fafc87fa2235d25603593d8; \
    fetch $D/simdutf-9.3.3/src/simdutf.h https://github.com/simdutf/simdutf/releases/download/v9.3.3/simdutf.h 90d39faf26030d18a6caec00b34a09ca4855804e7c2a9d59bf93d5d506347486; \
    fetch $D/simdutf-9.3.3/src/simdutf.cpp https://github.com/simdutf/simdutf/releases/download/v9.3.3/simdutf.cpp 566033aa28edfaaa12aff8dfcfc720bc0dea0af1c0a0462bbd903c4cba1814b7; \
    fetch /tmp/catch2.tgz https://github.com/catchorg/Catch2/archive/refs/tags/v3.16.0.tar.gz 0957cae5821b17ce07f0833aaa52b5137643a8382203221f363a8303c109af34; \
    tar -xzf /tmp/catch2.tgz --strip-components=1 -C $D/catch2-3.16.0/src; \
    fetch /tmp/glm.tgz https://github.com/g-truc/glm/archive/refs/tags/1.0.1.tar.gz 9f3174561fd26904b23f0db5e560971cbf9b3cbda0b280f04d5c379d03bf234c; \
    tar -xzf /tmp/glm.tgz --strip-components=1 -C $D/glm-1.0.1/src; \
    rm -f /tmp/catch2.tgz /tmp/glm.tgz; chmod -R a+rX,a-w $D

# The test suite loads 34 models from KhronosGroup/glTF-Sample-Assets (upstream CI clones the whole
# repository into tests/gltf/glTF-Sample-Assets; tests/main.cpp refuses to start without it). Only those
# models are sparse-fetched, at a pinned commit, into /opt/toolchains/deps/glTF-Sample-Assets-<sha>;
# build.sh symlinks the test path to it. The list is `grep -ho 'sampleAssets / "Models" / [^/]*' tests/*.cpp`.
ARG GLTF_SAMPLE_ASSETS_SHA=6927e3f720516e33929f0361d564a2c075f4b3d2
RUN set -eux; d=/opt/toolchains/deps/glTF-Sample-Assets-${GLTF_SAMPLE_ASSETS_SHA}; \
    git init -q "$d"; cd "$d"; \
    git remote add origin https://github.com/KhronosGroup/glTF-Sample-Assets; \
    printf '/Models/%s/\n' ABeautifulGame AnimatedCube BoomBox Box BoxTextured 'Box?With?Spaces' BrainStem \
      Cameras CarbonFibre ClearCoatTest Cube DiffuseTransmissionTest DirectionalLight Duck \
      EmissiveStrengthTest GlamVelvetSofa IridescenceDielectricSpheres IridescentDishWithOlives \
      LightsPunctualLamp MaterialsVariantsShoe MetalRoughSpheres SheenChair SimpleInstancing SimpleMorph \
      SimpleSkin SimpleSparseAccessor SpecGlossVsMetalRough SpecularTest Sponza StainedGlassLamp \
      TextureTransformMultiTest TrafficCone UnlitTest 'Unicode*Test' > /tmp/sparse; \
    git sparse-checkout set --no-cone --stdin < /tmp/sparse; \
    for i in 1 2 3 4 5; do git fetch -q --depth 1 --filter=blob:none origin "${GLTF_SAMPLE_ASSETS_SHA}" && break; sleep 5; done; \
    git -c advice.detachedHead=false checkout -q FETCH_HEAD; \
    test "$(git rev-parse HEAD)" = "${GLTF_SAMPLE_ASSETS_SHA}"; \
    test "$(ls Models | wc -l)" -eq 34; \
    rm -rf .git /tmp/sparse; chmod -R a+rX,a-w "$d"

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git
# history) is copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# Anything a Dockerfile step materializes into the tree (downloaded fixtures, generated headers,
# vendored deps) MUST be committed or (re)created by build.sh: rlenv's patch grader runs
# `git clean -ffdX` before every graded build, so a gitignored, untracked file is gone by then and
# every honest patch scores zero (SPEC §6.2 item 16; verify-repo.sh checks it).
#
# OPTIONAL compile-cache pre-fill (SPEC §6.2 item 18). Bases minted with /opt/mayhem/ccache/prefill
# run the build under rlenv's pinned ccache, so the patch grader's first (otherwise cold) rebuild is
# warm — this is what keeps large C/C++ targets inside the build time limit. Older bases fall back to
# the plain build; a missing or stale pre-fill only costs a cold cache. Never enable ccache in
# build.sh or via ENV/PATH, and keep the compiler resolving by name (CC=clang) or nothing is cached.
RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

# Run the project's functional tests at build time IF the repo ships them (mayhem/test.sh is
# optional — omit it only when the repo has no tests meaningful for RL). A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
