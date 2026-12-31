# Verify a published image

Replace `<image>:<tag>` with a published release tag from `v0.8.0` or later (for example `galaxioteam/gatling-maven-runtime:21-0.12.0`):

```bash
# 1. Verify keyless cosign signature
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>:<tag>

# 2. Verify SPDX SBOM attestation
cosign verify-attestation \
  --type spdxjson \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>:<tag>

# 3. Verify SLSA build provenance
gh attestation verify "oci://<image>:<tag>" --owner galax-io
```

The second command reads the SBOM of `linux/amd64`. To verify the SBOM of `linux/arm64`, pass the digest of that platform's manifest instead of the tag:

```bash
ARM64=$(docker buildx imagetools inspect --raw <image>:<tag> \
  | jq -r '.manifests[] | select(.platform.architecture == "arm64") | .digest')

cosign verify-attestation \
  --type spdxjson \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>@$ARM64
```
