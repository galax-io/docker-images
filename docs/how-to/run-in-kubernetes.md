# Run Gatling in Kubernetes with a hardened PodSpec

The manifest below runs `galaxioteam/gatling-sbt-runtime:21-0.12.0` as non-root UID `65532`, with a read-only root filesystem, all Linux capabilities dropped, privilege escalation disabled, and the `RuntimeDefault` seccomp profile. An init container copies the image's pre-warmed sbt and Coursier caches into writable `emptyDir` volumes so they stay available under `readOnlyRootFilesystem: true`.

For Maven or Gradle cache and build output paths, see [Writable paths for read-only root filesystems](../reference/images.md#writable-paths-for-read-only-root-filesystems).

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gatling-sbt-run
spec:
  restartPolicy: Never
  securityContext:
    runAsNonRoot: true
    runAsUser: 65532
    runAsGroup: 65532
    fsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  initContainers:
    - name: seed-caches
      image: galaxioteam/gatling-sbt-runtime:21-0.12.0
      args:
        - "cp -a /home/nonroot/.sbt/. /seed/sbt/ && cp -a /home/nonroot/.cache/. /seed/cache/"
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: sbt-home
          mountPath: /seed/sbt
        - name: coursier-cache
          mountPath: /seed/cache
  containers:
    - name: gatling
      image: galaxioteam/gatling-sbt-runtime:21-0.12.0
      args:
        - 'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: sbt-home
          mountPath: /home/nonroot/.sbt
        - name: coursier-cache
          mountPath: /home/nonroot/.cache
        - name: project
          mountPath: /project
          readOnly: true
        - name: project-target
          mountPath: /project/target
        - name: project-meta-target
          mountPath: /project/project/target
  volumes:
    - name: tmp
      emptyDir: {}
    - name: sbt-home
      emptyDir: {}
    - name: coursier-cache
      emptyDir: {}
    - name: project-target
      emptyDir: {}
    - name: project-meta-target
      emptyDir: {}
    - name: project
      persistentVolumeClaim:
        claimName: gatling-project-pvc
```

For Maven (`galaxioteam/gatling-maven-runtime`), seed `/home/nonroot/.m2` only if the run downloads artifacts outside the warmed cache (or pass `-o` for offline execution) and mount a writable volume at `/project/target`. For Gradle (`galaxioteam/gatling-gradle-runtime`), seed `/home/nonroot/.gradle` and mount writable volumes at `/project/build` and `/project/.gradle`.
