---
detected_at: 8eeeb5d
ecosystems: [bash]
default: bash
stacks:
  bash:
    cwd: .
    runner: bash
    single: null
    file: 'bash {file}'
    suite: null
    watch: null
    coverage: null
    mutation: null
    acceptance: null
    property: null
    approval: null
    contract: null
    test_glob: "{tests/test_*.sh,scripts/*_test.sh}"
    exemplar:
      unit: tests/test_build_agent_runner.sh
      acceptance: tests/test_pull_request_build.sh
    helpers: []
verified: [file]
suite_baseline: red
suite_seconds: 5
---

# TDD Stack Profile

## Conventions to match

- Tests are standalone bash/POSIX shell scripts: `tests/test_*.sh` for repository scripts, workflows, and image checks, and `scripts/check-speckit_test.sh` for the Spec Kit manifest checker.
- Hermetic script tests build an isolated `mktemp -d` workspace with `trap 'rm -rf "$tmpdir"' EXIT INT TERM`, stub external binaries (`docker`, `buildctl`, `galaxio`, `sbt`) under `${tmpdir}/mockbin` on `PATH`, assert exact arguments/files/exit codes via local `fail`/`assert_*` helpers, and print `PASS:`/`✓` lines.
- All shell scripts use `set -euo pipefail` (or `set -eu` for POSIX `sh` such as `tests/test_sbt_warmup.sh`), pass `shellcheck --severity=warning`, and follow `shfmt -i 2 -ci`.
- Exemplars to imitate: `tests/test_build_agent_runner.sh` for mocked-CLI unit tests, `tests/test_pull_request_build.sh` for workflow/contract acceptance assertions.

## Notes and constraints

- **Red baseline (`suite_baseline: red`, `suite: null`):**
  - `tests/test_check_spdx_headers.sh` **FAILS** on baseline at FR-010 (`FAIL: expected a job named 'SPDX headers' in .github/workflows/shellcheck.yml`). Its 16 functional checks (FR-001..FR-009) and `bash .github/scripts/check-spdx-headers.sh` (`ok: 4 shell scripts carry the SPDX header`) pass, but `.github/workflows/shellcheck.yml` has only the `shellcheck` job and no `SPDX headers` job. Because the full hermetic test set is red on baseline, `suite` is recorded as `null`.
- **Environment-blocked hermetic test:**
  - `tests/test_buildkit_build.sh` is **environment-blocked** on non-root macOS because `.github/scripts/buildkit-build.sh` invokes `sudo -E "${buildkitd_cmd[@]}"` whenever `id -u` is non-zero and `sudo` is on `PATH`, blocking for an interactive password prompt (`Password:`).
- **Passing hermetic tests (`file` verified, ~5s combined):**
  - `bash tests/test_build_agent_builder.sh` (9 passed)
  - `bash tests/test_build_agent_runner.sh` (3 passed)
  - `bash tests/test_pull_request_build.sh` (3 passed)
  - `bash tests/test_sbt_warmup.sh` (4 passed)
  - `bash scripts/check-speckit_test.sh` (25 passed, 0 failed)
  - `shellcheck --severity=warning resources/*.sh scripts/*.sh tests/*.sh .github/scripts/*.sh` also passes with 0 warnings (`hadolint` is not installed locally).
- **Container-dependent acceptance tests (`acceptance: null`):**
  - `tests/test_runtime_smoke.sh <image>` and `tests/test_integration.sh <IMAGE_REF> [IMAGE_TYPE]` pull and run built container images via `docker pull` / `docker run` and cannot run hermetically without a built/published image and Docker daemon.
- **`single` is `null`:** Standalone `test_*.sh` and `*_test.sh` scripts have no per-test filter flag; run the whole file via `file` (`bash {file}`).
- **Absent capabilities:** `watch: null`, `coverage: null`, `mutation: null`, `property: null`, `approval: null`, `contract: null`. Use deliberate-mutant spot checks during verification.
