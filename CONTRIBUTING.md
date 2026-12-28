# Contributing

## How to test an image

The hermetic suites are the test command of [`.ai-sdlc/verification.yaml`](.ai-sdlc/verification.yaml). These need Docker and an image:

```bash
tests/test_runtime_smoke.sh <image>                                         # a runtime image: user, build tool, entrypoint
tests/test_integration.sh <image> [image-type]                              # a pulled image of any role
tests/run_gatling_simulation.sh <runtime image> <sbt|maven|gradle>          # a simulation of tests/fixtures/<tool>
tests/run_demo_simulations.sh <sbt runtime image> <demo-repository checkout> # the HTTP simulations of demo-repository
```

## How to turn the commit hooks on

Once per clone: `brew install lefthook shfmt shellcheck hadolint`, then `scripts/install-hooks.sh`. The commit hook runs the jobs of `lefthook.yml`, and CI runs the same.
