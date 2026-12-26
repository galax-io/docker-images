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

buildkit_log="$(mktemp)"
docker_tar=""
used_sudo="false"
buildkitd_cmd=("${BUILDKITD_BIN}" --addr "${BUILDKIT_ADDR}")

if [[ "${BUILDKITD_USE_SUDO}" != "false" && "$(id -u)" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
  buildkitd_cmd=(sudo -E "${buildkitd_cmd[@]}")
  used_sudo="true"
fi

# shellcheck disable=SC2329
cleanup() {
  if [[ -n "${buildkitd_pid:-}" ]]; then
    if [[ "${used_sudo}" == "true" ]]; then
      sudo pkill -TERM -P "${buildkitd_pid}" 2>/dev/null || true
      sudo kill "${buildkitd_pid}" 2>/dev/null || true
      wait "${buildkitd_pid}" 2>/dev/null || true
    elif kill -0 "${buildkitd_pid}" 2>/dev/null; then
      kill "${buildkitd_pid}" 2>/dev/null || true
      wait "${buildkitd_pid}" 2>/dev/null || true
    fi
  fi
  rm -f "${buildkit_log}"
  if [[ -n "${docker_tar}" ]]; then
    rm -f "${docker_tar}"
  fi
}

trap cleanup EXIT INT TERM

run_buildctl() {
  local record_metrics="$1"
  shift
  local start_ts end_ts duration_s progress_log total_steps cached_steps cache_hit_pct rc
  if [[ "${record_metrics}" == "true" && -n "${METRICS_FILE:-}" ]]; then
    progress_log="$(mktemp)"
    start_ts="$(date +%s)"
    rc=0
    buildctl "$@" 2>"${progress_log}" || rc=$?
    cat "${progress_log}" >&2
    end_ts="$(date +%s)"
    duration_s="$((end_ts - start_ts))"
    if [[ "${rc}" -ne 0 ]]; then
      cat "${buildkit_log}" >&2
      rm -f "${progress_log}"
      return "${rc}"
    fi
    read -r total_steps cached_steps < <(
      awk '
        /^#[0-9]+ / {
          id = $1
          if ($2 != "[internal]" && $0 ~ /^#[0-9]+ \[/) {
            steps[id] = 1
          }
          if ($2 == "CACHED") {
            cached[id] = 1
          }
        }
        END {
          t = 0; c = 0
          for (id in steps) {
            t++
            if (id in cached) c++
          }
          print t, c
        }
      ' "${progress_log}"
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
    rm -f "${progress_log}"
  else
    if ! buildctl "$@"; then
      cat "${buildkit_log}" >&2
      return 1
    fi
  fi
}

"${buildkitd_cmd[@]}" >"${buildkit_log}" 2>&1 &
buildkitd_pid=$!

for ((attempt = 0; attempt < 30; attempt++)); do
  if buildctl --addr "${BUILDKIT_ADDR}" debug workers >/dev/null 2>&1; then
    if [[ "${DOCKER_LOAD}" == "true" ]]; then
      docker_tar="$(mktemp)"
      docker_output="type=docker,name=${image_refs[0]},dest=${docker_tar}"
      if [[ -n "${OCI_LAYOUT_DIR:-}" ]]; then
        run_buildctl true "${common_buildctl_args[@]}" --output "${image_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
        run_buildctl false "${common_buildctl_args[@]}" --output "${docker_output}"
      else
        run_buildctl true "${common_buildctl_args[@]}" --output "${docker_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
      fi
      docker load -i "${docker_tar}"
    else
      run_buildctl true "${common_buildctl_args[@]}" --output "${image_output}" ${cache_export_args[@]+"${cache_export_args[@]}"} ${metadata_args[@]+"${metadata_args[@]}"}
    fi
    exit 0
  fi
  sleep 1
done

cat "${buildkit_log}" >&2
echo "BuildKit daemon did not become ready" >&2
exit 1
