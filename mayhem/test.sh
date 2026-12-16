#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Upstream's Catch2 suite (tests/*.cpp), built by build.sh with normal flags, with the glTF-Sample-Assets
# models build.sh links in. mayhem/fastgltf_tests.list names every upstream test case (all 142); each must
# be reported, and none may fail. Four cases SKIP themselves upstream (three need the separate glTF_Physics
# repository, which upstream CI does not fetch either; one needs a local folder path set in the source)
# and are counted as skipped.
RUNNER="$SRC/build/mayhem-tests/tests/fastgltf_tests"
LIST="$SRC/mayhem/fastgltf_tests.list"
JUNIT="$(mktemp -d)/fastgltf_tests.xml"
if [ ! -x "$RUNNER" ]; then
  echo "test.sh: $RUNNER missing — run mayhem/build.sh first" >&2
  emit_ctrf "catch2" 0 1 0
  exit 1
fi
"$RUNNER" --input-file "$LIST" --reporter console --reporter "junit::out=$JUNIT"
rc=$?
counts=$(python3 -I - "$JUNIT" "$LIST" <<'PY'
import sys, xml.etree.ElementTree as ET
junit, lst = sys.argv[1], sys.argv[2]
# Catch2 test specs escape a comma with a backslash; junit names carry the plain name.
want = [l.rstrip("\n").replace("\\,", ",") for l in open(lst, encoding="utf-8") if l.strip()]
status = {}
try:
    root = ET.parse(junit).getroot()
    for tc in root.iter("testcase"):
        # junit names are "<test case>/<section>..."; test case names may contain "/" themselves
        full = tc.get("name", "")
        owners = [w for w in want if full == w or full.startswith(w + "/")]
        if not owners:
            continue
        name = max(owners, key=len)
        bad = tc.find("failure") is not None or tc.find("error") is not None
        skip = tc.find("skipped") is not None
        # a case fails if any of its entries failed, and is skipped only if every entry was skipped
        cur = "fail" if bad else ("skip" if skip else "pass")
        prev = status.get(name)
        if prev is None or cur == "fail" or (cur == "pass" and prev == "skip"):
            status[name] = cur
except Exception as e:
    print("junit parse failed:", e, file=sys.stderr)
p = f = s = 0
for n in want:
    st = status.get(n)
    if st is None:
        print("NOT RUN:", n, file=sys.stderr); f += 1
    elif st == "fail":
        print("FAILED:", n, file=sys.stderr); f += 1
    elif st == "skip":
        s += 1
    else:
        p += 1
print(p, f, s)
PY
)
read -r passed failed skipped <<<"${counts:-0 1 0}"
if [ "$rc" -ne 0 ] && [ "$failed" -eq 0 ]; then failed=1; fi
emit_ctrf "catch2" "$passed" "$failed" "$skipped"
