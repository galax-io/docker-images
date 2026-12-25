#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Verifies built image security and budget contracts:
#   1. Runtime non-root UID 65532 (unless SKIP_UID_CHECK=true)
#   2. OCI config.User is nonroot/65532, compressed layer sum <= budget, layer count <= budget
#   3. BuildKit duration and cache hit rate warning (when BUILD_METRICS_FILE is provided)
#   4. Appends a row to GITHUB_STEP_SUMMARY (when set)

: "${IMAGE_REF:?IMAGE_REF is required}"
: "${IMAGE_ROLE:?IMAGE_ROLE is required}"

REPO_ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUDGETS_FILE="${BUDGETS_FILE:-${REPO_ROOT}/.github/image-budgets.env}"
SKIP_UID_CHECK="${SKIP_UID_CHECK:-false}"
OCI_LAYOUT_DIR="${OCI_LAYOUT_DIR:-}"
BUILD_METRICS_FILE="${BUILD_METRICS_FILE:-}"

role_key="$(printf '%s' "${IMAGE_ROLE}" | tr '[:lower:]-' '[:upper:]_')"

read_env_value() {
  local file="$1"
  local key="$2"
  awk -F= -v k="${key}" '$1 == k { print substr($0, length(k) + 2); exit }' "${file}"
}

errors=0
uid_display="skipped"
compressed_mb="n/a"
max_mb="n/a"
layer_count="n/a"
max_layers="n/a"
cache_display="n/a"
duration_display="n/a"

if [[ -f "${BUDGETS_FILE}" ]]; then
  max_mb="$(read_env_value "${BUDGETS_FILE}" "MAX_COMPRESSED_MB_${role_key}")"
  max_layers="$(read_env_value "${BUDGETS_FILE}" "MAX_LAYERS_${role_key}")"
  min_cache_pct="$(read_env_value "${BUDGETS_FILE}" "MIN_CACHE_HIT_PCT_${role_key}")"
else
  printf 'FAIL: budgets file not found: %s\n' "${BUDGETS_FILE}" >&2
  exit 1
fi

if [[ -z "${max_mb}" || -z "${max_layers}" || -z "${min_cache_pct}" ]]; then
  printf 'FAIL: missing budget keys for role %s (%s) in %s\n' "${IMAGE_ROLE}" "${role_key}" "${BUDGETS_FILE}" >&2
  exit 1
fi

if [[ "${SKIP_UID_CHECK}" != "true" ]]; then
  uid_out="$(docker run --rm --entrypoint "" "${IMAGE_REF}" id -u 2>&1 || true)"
  uid_out="$(printf '%s' "${uid_out}" | tr -d '[:space:]')"
  uid_display="${uid_out}"
  if [[ "${uid_out}" != "65532" ]]; then
    printf 'FAIL: %s expected UID 65532, got %s\n' "${IMAGE_REF}" "${uid_out}" >&2
    errors=$((errors + 1))
  else
    printf 'PASS: %s runtime UID is 65532\n' "${IMAGE_REF}"
  fi
fi

if [[ -n "${OCI_LAYOUT_DIR}" ]]; then
  index_file="${OCI_LAYOUT_DIR}/index.json"
  if [[ ! -f "${index_file}" ]]; then
    printf 'FAIL: OCI index not found: %s\n' "${index_file}" >&2
    exit 1
  fi

  manifest_digest="$(jq -er '.manifests[0].digest' "${index_file}")"
  manifest_hex="${manifest_digest#sha256:}"
  manifest_file="${OCI_LAYOUT_DIR}/blobs/sha256/${manifest_hex}"
  if [[ ! -f "${manifest_file}" ]]; then
    printf 'FAIL: OCI manifest blob not found: %s\n' "${manifest_file}" >&2
    exit 1
  fi

  config_digest="$(jq -er '.config.digest' "${manifest_file}")"
  config_hex="${config_digest#sha256:}"
  config_file="${OCI_LAYOUT_DIR}/blobs/sha256/${config_hex}"
  if [[ ! -f "${config_file}" ]]; then
    printf 'FAIL: OCI config blob not found: %s\n' "${config_file}" >&2
    exit 1
  fi

  oci_user="$(jq -r '.config.User // ""' "${config_file}")"
  case "${oci_user}" in
    nonroot | nonroot:nonroot | 65532 | 65532:65532)
      printf 'PASS: %s OCI config.User is %s\n' "${IMAGE_REF}" "${oci_user}"
      ;;
    *)
      printf 'FAIL: %s OCI config.User is "%s", expected nonroot or 65532\n' "${IMAGE_REF}" "${oci_user}" >&2
      errors=$((errors + 1))
      ;;
  esac

  layer_bytes="$(jq -r '[.layers[].size] | add // 0' "${manifest_file}")"
  layer_count="$(jq -r '.layers | length' "${manifest_file}")"
  compressed_mb="$(((layer_bytes + 524288) / 1048576))"

  if [[ "${compressed_mb}" -gt "${max_mb}" ]]; then
    printf 'FAIL: %s compressed size %d MB exceeds budget %d MB\n' "${IMAGE_REF}" "${compressed_mb}" "${max_mb}" >&2
    errors=$((errors + 1))
  else
    printf 'PASS: %s compressed size %d MB <= budget %d MB\n' "${IMAGE_REF}" "${compressed_mb}" "${max_mb}"
  fi

  if [[ "${layer_count}" -gt "${max_layers}" ]]; then
    printf 'FAIL: %s layer count %d exceeds budget %d\n' "${IMAGE_REF}" "${layer_count}" "${max_layers}" >&2
    errors=$((errors + 1))
  else
    printf 'PASS: %s layer count %d <= budget %d\n' "${IMAGE_REF}" "${layer_count}" "${max_layers}"
  fi
fi

if [[ -n "${BUILD_METRICS_FILE}" && -r "${BUILD_METRICS_FILE}" ]]; then
  duration_s="$(read_env_value "${BUILD_METRICS_FILE}" "DURATION_SECONDS")"
  total_steps="$(read_env_value "${BUILD_METRICS_FILE}" "TOTAL_STEPS")"
  cached_steps="$(read_env_value "${BUILD_METRICS_FILE}" "CACHED_STEPS")"
  cache_hit_pct="$(read_env_value "${BUILD_METRICS_FILE}" "CACHE_HIT_PCT")"

  duration_display="${duration_s:-0}s"
  cache_display="${cached_steps:-0}/${total_steps:-0} (${cache_hit_pct:-0}%)"

  if [[ "${total_steps:-0}" -gt 0 && "${cache_hit_pct:-0}" -lt "${min_cache_pct}" ]]; then
    printf '::warning::BuildKit cache hit rate for %s is %s%% (%s/%s), below threshold %s%%\n' \
      "${IMAGE_REF}" "${cache_hit_pct}" "${cached_steps}" "${total_steps}" "${min_cache_pct}" >&2
  fi
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  if [[ ! -s "${GITHUB_STEP_SUMMARY}" ]] || ! grep -qF '| Image | UID |' "${GITHUB_STEP_SUMMARY}" 2>/dev/null; then
    {
      echo '| Image | UID | Compressed (MB) | Budget (MB) | Layers | Max Layers | Cache Hits | Duration |'
      echo '|---|---|---|---|---|---|---|---|'
    } >>"${GITHUB_STEP_SUMMARY}"
  fi
  printf '| `%s` | `%s` | %s | %s | %s | %s | %s | %s |\n' \
    "${IMAGE_REF}" "${uid_display}" "${compressed_mb}" "${max_mb}" \
    "${layer_count}" "${max_layers}" "${cache_display}" "${duration_display}" >>"${GITHUB_STEP_SUMMARY}"
fi

[[ "${errors}" -eq 0 ]]
