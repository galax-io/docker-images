#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

: "${IMAGE_NAME:?IMAGE_NAME is required}"
: "${IMAGE_TAGS:?IMAGE_TAGS is required}"
: "${DOCKERFILE_PATH:?DOCKERFILE_PATH is required}"
: "${CACHE_REF:?CACHE_REF is required}"

CONTEXT_DIR="${CONTEXT_DIR:-.}"
PUSH_IMAGE="${PUSH_IMAGE:-true}"
# false: the build writes no cache to the registry; with PUSH_IMAGE=false it writes nothing there.
CACHE_EXPORT="${CACHE_EXPORT:-true}"
DOCKER_LOAD="${DOCKER_LOAD:-false}"
OUTPUT_FLAGS="${OUTPUT_FLAGS:-oci-mediatypes=true,name-canonical=true,push=${PUSH_IMAGE}}"
BUILDKIT_ADDR="${BUILDKIT_ADDR:-tcp://127.0.0.1:1234}"
BUILDKITD_BIN="${BUILDKITD_BIN:-/usr/local/bin/buildkitd}"
BUILDKITD_USE_SUDO="${BUILDKITD_USE_SUDO:-auto}"
BUILDCTL_MAX_ATTEMPTS="${BUILDCTL_MAX_ATTEMPTS:-3}"
BUILDCTL_RETRY_DELAY="${BUILDCTL_RETRY_DELAY:-5}"

if ! [[ "${BUILDCTL_MAX_ATTEMPTS}" =~ ^[1-9][0-9]*$ ]]; then
  echo "BUILDCTL_MAX_ATTEMPTS must be a positive integer (got: ${BUILDCTL_MAX_ATTEMPTS})" >&2
  exit 1
fi
if ! [[ "${BUILDCTL_RETRY_DELAY}" =~ ^(0|[1-9][0-9]*)$ ]]; then
  echo "BUILDCTL_RETRY_DELAY must be a non-negative integer (got: ${BUILDCTL_RETRY_DELAY})" >&2
  exit 1
fi

non_empty_lines() {
  printf '%s\n' "$1" | sed '/^[[:space:]]*$/d'
}

tag_lines=()
while IFS= read -r tag_line; do
  tag_lines+=("${tag_line}")
done < <(non_empty_lines "${IMAGE_TAGS}")

if [[ "${#tag_lines[@]}" -eq 0 ]]; then
  echo "No image tags provided" >&2
  exit 1
fi

image_refs=()
for tag in "${tag_lines[@]}"; do
  image_refs+=("${IMAGE_NAME}:${tag}")
done

image_names_csv="$(
  IFS=,
  echo "${image_refs[*]}"
)"
image_output="type=image,\"name=${image_names_csv}\",${OUTPUT_FLAGS}"

# OCI_LAYOUT_DIR: write the image there as an OCI layout instead, for a later build of this job to stand on
# (OCI_CONTEXT). Only a build that publishes nothing may.
if [[ -n "${OCI_LAYOUT_DIR:-}" ]]; then
  if [[ "${PUSH_IMAGE}" != "false" ]]; then
    echo "OCI_LAYOUT_DIR needs PUSH_IMAGE=false" >&2
    exit 1
  fi
  image_output="type=oci,dest=${OCI_LAYOUT_DIR},tar=false"
fi

# DOCKER_LOAD: export a Docker-format tarball and load it into the local Docker daemon.
if [[ "${DOCKER_LOAD}" == "true" && "${PUSH_IMAGE}" != "false" ]]; then
  echo "DOCKER_LOAD needs PUSH_IMAGE=false" >&2
  exit 1
fi

common_buildctl_args=(
  --addr "${BUILDKIT_ADDR}"
  build
  --frontend=dockerfile.v0
  --local "context=${CONTEXT_DIR}"
  --local "dockerfile=${CONTEXT_DIR}"
  --opt "filename=${DOCKERFILE_PATH}"
  --import-cache "type=registry,ref=${CACHE_REF}"
)

# PLATFORMS: comma-separated target platforms; unset builds for the daemon's own.
if [[ -n "${PLATFORMS:-}" ]]; then
  common_buildctl_args+=(--opt "platform=${PLATFORMS}")
fi

if [[ -n "${BUILD_ARGS:-}" ]]; then
  while IFS= read -r build_arg; do
    common_buildctl_args+=(--opt "build-arg:${build_arg}")
  done < <(non_empty_lines "${BUILD_ARGS}")
fi

# OCI_CONTEXT: lines `name=dir`; a `FROM name` of the Dockerfile is the one image of the OCI layout in `dir`.
if [[ -n "${OCI_CONTEXT:-}" ]]; then
  while IFS= read -r context_line; do
    name="${context_line%%=*}"
    layout="${context_line#*=}"
    if ! digest="$(jq -er '.manifests[0].digest' "${layout}/index.json")"; then
      echo "No image in the OCI layout ${layout} of ${name}" >&2
      exit 1
    fi
    common_buildctl_args+=(--oci-layout "${name}=${layout}" --opt "context:${name}=oci-layout://${name}@${digest}")
  done < <(non_empty_lines "${OCI_CONTEXT}")
fi

cache_export_args=()
if [[ "${CACHE_EXPORT}" == "true" ]]; then
  cache_export_args+=(--export-cache "type=registry,ref=${CACHE_REF},mode=max,image-manifest=true,oci-mediatypes=true")
fi

metadata_args=()
if [[ -n "${METADATA_FILE:-}" ]]; then
  metadata_args+=(--metadata-file "${METADATA_FILE}")
fi

if [[ -n "${METRICS_FILE:-}" ]]; then
  common_buildctl_args+=(--progress=plain)
fi

echo "Building ${IMAGE_NAME} from ${DOCKERFILE_PATH}"
printf 'Tags:\n%s\n' "${IMAGE_TAGS}"
printf 'Cache ref: %s\n' "${CACHE_REF}"

buildkit_log=""
buildkitd_pid=""
buildkit_log_emitted="false"
docker_tar=""
current_attempt_log=""
executed_steps_file=""
used_sudo="false"
buildkitd_cmd=("${BUILDKITD_BIN}" --addr "${BUILDKIT_ADDR}")

if [[ "${BUILDKITD_USE_SUDO}" != "false" && "$(id -u)" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
  buildkitd_cmd=(sudo -E "${buildkitd_cmd[@]}")
  used_sudo="true"
fi

is_buildkitd_alive() {
  local stat_out=""
  if [[ -z "${buildkitd_pid:-}" ]]; then
    return 1
  fi
  if [[ "${used_sudo}" == "true" ]]; then
    stat_out="$(sudo ps -o stat= -p "${buildkitd_pid}" 2>/dev/null || true)"
  else
    stat_out="$(ps -o stat= -p "${buildkitd_pid}" 2>/dev/null || true)"
  fi
  stat_out="${stat_out#"${stat_out%%[![:space:]]*}"}"
  [[ -n "${stat_out}" && "${stat_out}" != Z* ]]
}

stop_buildkitd() {
  if [[ -z "${buildkitd_pid:-}" ]]; then
    return 0
  fi
  if [[ "${used_sudo}" == "true" ]]; then
    sudo pkill -TERM -P "${buildkitd_pid}" 2>/dev/null || true
    sudo kill "${buildkitd_pid}" 2>/dev/null || true
    wait "${buildkitd_pid}" 2>/dev/null || true
  elif kill -0 "${buildkitd_pid}" 2>/dev/null; then
    kill "${buildkitd_pid}" 2>/dev/null || true
    wait "${buildkitd_pid}" 2>/dev/null || true
  fi
  buildkitd_pid=""
}

start_buildkitd() {
  local attempt
  "${buildkitd_cmd[@]}" >>"${buildkit_log}" 2>&1 &
  buildkitd_pid=$!
  for ((attempt = 0; attempt < 30; attempt++)); do
    if buildctl --addr "${BUILDKIT_ADDR}" debug workers >/dev/null 2>&1; then
      return 0
    fi
    if ! is_buildkitd_alive; then
      echo "BuildKit daemon exited before becoming ready" >&2
      stop_buildkitd
      return 1
    fi
    sleep 1
  done
  echo "BuildKit daemon did not become ready" >&2
  return 1
}

emit_buildkit_log() {
  if [[ "${buildkit_log_emitted}" == "true" || -z "${buildkit_log:-}" || ! -f "${buildkit_log}" ]]; then
    return 0
  fi
  buildkit_log_emitted="true"
  printf '=== buildkitd log ===\n' >&2
  if [[ -s "${buildkit_log}" ]]; then
    cat "${buildkit_log}" >&2
  else
    printf '(empty)\n' >&2
  fi
  printf '=== end buildkitd log ===\n' >&2
}

# shellcheck disable=SC2329
cleanup() {
  stop_buildkitd
  emit_buildkit_log
  if [[ -n "${buildkit_log:-}" ]]; then
    rm -f "${buildkit_log}"
  fi
  if [[ -n "${docker_tar:-}" ]]; then
    rm -f "${docker_tar}"
  fi
  if [[ -n "${current_attempt_log:-}" ]]; then
    rm -f "${current_attempt_log}"
  fi
  if [[ -n "${executed_steps_file:-}" ]]; then
    rm -f "${executed_steps_file}"
  fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

classify_buildctl_failure() {
  local attempt_log="$1"
  local rc="$2"
  local error_line=""
  if ! is_buildkitd_alive; then
    printf 'buildkitd exited unexpectedly\n'
    return 0
  fi
  if ! buildctl --addr "${BUILDKIT_ADDR}" debug workers >/dev/null 2>&1; then
    printf 'buildkitd is unresponsive\n'
    return 0
  fi
  if grep -qiE 'dockerfile parse error|failed to solve:.*process .* did not complete successfully' "${attempt_log}"; then
    printf 'Dockerfile build error\n'
    return 0
  fi
  error_line="$(grep -E '^(ERROR|error):' "${attempt_log}" | tail -n 1 || true)"
  if [[ -n "${error_line}" ]]; then
    printf '%s\n' "${error_line}"
    return 0
  fi
  printf 'buildctl exited with status %d\n' "${rc}"
}

record_executed_steps() {
  local attempt_log="$1"
  local target_file="$2"
  awk '
    /^#[0-9]+ / {
      id = $1
      if ($2 != "[internal]" && $0 ~ /^#[0-9]+ \[/) {
        steps[id] = substr($0, index($0, "["))
      }
      if ($2 == "CACHED") {
        cached[id] = 1
      }
    }
    END {
      for (id in steps) {
        if (!(id in cached)) {
          print steps[id]
        }
      }
    }
  ' "${attempt_log}" >>"${target_file}"
}

write_metrics() {
  local overall_start_ts="$1"
  local attempt_log="$2"
  local prior_file="$3"
  local end_ts duration_s total_steps cached_steps cache_hit_pct
  end_ts="$(date +%s)"
  duration_s="$((end_ts - overall_start_ts))"
  read -r total_steps cached_steps < <(
    awk -v prior="${prior_file}" '
      BEGIN {
        if (prior != "") {
          while ((getline line < prior) > 0) {
            if (line != "") {
              prior_executed[line] = 1
            }
          }
          close(prior)
        }
      }
      /^#[0-9]+ / {
        id = $1
        if ($2 != "[internal]" && $0 ~ /^#[0-9]+ \[/) {
          steps[id] = substr($0, index($0, "["))
        }
        if ($2 == "CACHED") {
          cached[id] = 1
        }
      }
      END {
        t = 0; c = 0
        for (id in steps) {
          t++
          if ((id in cached) && !(steps[id] in prior_executed)) {
            c++
          }
        }
        print t, c
      }
    ' "${attempt_log}"
  )
  if [[ "${total_steps}" -eq 0 ]]; then
    cache_hit_pct=0
  else
    cache_hit_pct="$((cached_steps * 100 / total_steps))"
  fi
  {
    printf 'DURATION_SECONDS=%d\n' "${duration_s}"
    printf 'TOTAL_STEPS=%d\n' "${total_steps}"
    printf 'CACHED_STEPS=%d\n' "${cached_steps}"
    printf 'CACHE_HIT_PCT=%d\n' "${cache_hit_pct}"
  } >"${METRICS_FILE}"
}

run_buildctl() {
  local metrics_mode="$1"
  shift
  local track_metrics="false"
  local overall_start_ts rc attempt failure_reason
  case "${metrics_mode}" in
    --metrics)
      if [[ -n "${METRICS_FILE:-}" ]]; then
        track_metrics="true"
      fi
      ;;
    --no-metrics) ;;
    *)
      echo "Internal error: unknown run_buildctl mode '${metrics_mode}'" >&2
      return 1
      ;;
  esac
  overall_start_ts="$(date +%s)"
  if [[ "${track_metrics}" == "true" ]]; then
    executed_steps_file="$(mktemp)"
  fi
  for ((attempt = 1; attempt <= BUILDCTL_MAX_ATTEMPTS; attempt++)); do
    rc=0
    current_attempt_log="$(mktemp)"
    buildctl "$@" 2>"${current_attempt_log}" || rc=$?
    cat "${current_attempt_log}" >&2
    if [[ "${rc}" -eq 0 ]]; then
      if [[ "${track_metrics}" == "true" ]]; then
        write_metrics "${overall_start_ts}" "${current_attempt_log}" "${executed_steps_file}"
      fi
      rm -f "${current_attempt_log}"
      current_attempt_log=""
      if [[ -n "${executed_steps_file}" ]]; then
        rm -f "${executed_steps_file}"
        executed_steps_file=""
      fi
      return 0
    fi
    failure_reason="$(classify_buildctl_failure "${current_attempt_log}" "${rc}")"
    if [[ "${track_metrics}" == "true" ]]; then
      record_executed_steps "${current_attempt_log}" "${executed_steps_file}"
    fi
    rm -f "${current_attempt_log}"
    current_attempt_log=""
    if [[ "${failure_reason}" == "Dockerfile build error" ]]; then
      echo "buildctl failed on attempt ${attempt}/${BUILDCTL_MAX_ATTEMPTS} (exit ${rc}; ${failure_reason}; not retrying)" >&2
      if [[ -n "${executed_steps_file}" ]]; then
        rm -f "${executed_steps_file}"
        executed_steps_file=""
      fi
      return "${rc}"
    fi
    if ((attempt < BUILDCTL_MAX_ATTEMPTS)); then
      echo "buildctl failed on attempt ${attempt}/${BUILDCTL_MAX_ATTEMPTS} (exit ${rc}; ${failure_reason}); retrying in ${BUILDCTL_RETRY_DELAY}s..." >&2
      if ((BUILDCTL_RETRY_DELAY > 0)); then
        sleep "${BUILDCTL_RETRY_DELAY}"
      fi
      if [[ "${failure_reason}" == "buildkitd exited unexpectedly" || "${failure_reason}" == "buildkitd is unresponsive" ]] || ! is_buildkitd_alive; then
        echo "buildkitd is unhealthy (${failure_reason}); restarting daemon before attempt $((attempt + 1))/${BUILDCTL_MAX_ATTEMPTS}..." >&2
        stop_buildkitd
        if ! start_buildkitd; then
          echo "buildctl retry aborted: failed to restart buildkitd" >&2
          if [[ -n "${executed_steps_file}" ]]; then
            rm -f "${executed_steps_file}"
            executed_steps_file=""
          fi
          return "${rc}"
        fi
      fi
    else
      echo "buildctl failed after ${BUILDCTL_MAX_ATTEMPTS} attempt(s) (exit ${rc}; ${failure_reason})" >&2
      if [[ -n "${executed_steps_file}" ]]; then
        rm -f "${executed_steps_file}"
        executed_steps_file=""
      fi
      return "${rc}"
    fi
  done
}

buildkit_log="$(mktemp)"
start_buildkitd || exit 1

if [[ "${DOCKER_LOAD}" == "true" ]]; then
  docker_tar="$(mktemp)"
  docker_output="type=docker,name=${image_refs[0]},dest=${docker_tar}"
  if [[ -n "${OCI_LAYOUT_DIR:-}" ]]; then
    run_buildctl --metrics "${common_buildctl_args[@]}" --output "${image_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
    run_buildctl --no-metrics "${common_buildctl_args[@]}" --output "${docker_output}"
  else
    run_buildctl --metrics "${common_buildctl_args[@]}" --output "${docker_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
  fi
  docker load -i "${docker_tar}"
else
  run_buildctl --metrics "${common_buildctl_args[@]}" --output "${image_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
fi
