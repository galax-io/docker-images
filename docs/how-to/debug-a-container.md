# Inspect a Gatling container with a debug image

Swap `gatling-<tool>-runtime` for the matching `gatling-<tool>-debug` image when you need `curl`, `git`, `jq`, `nc` (`netcat`), or `ps` inside the container:

```bash
docker run --rm -it \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-debug:21-0.12.0 \
  'cd /project && curl -fsSI https://example.com && exec bash'
```
