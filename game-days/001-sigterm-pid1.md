# 001: Does the shutdown handler run when a shell starts the app?

2026-12-03. Found in the break step of the container unit (plan week 8).

## The question

`app/server.js` drains on SIGTERM: it stops accepting connections, closes MongoDB and exits 0. Does
that handler run when the container starts node through a shell, the way an entrypoint script does
when it doesn't use `exec`?

## Prediction (written before running)

**Run 1**, exec form `CMD ["node", "server.js"]`:
- `docker stop` takes about 10 s, because I read the app's 10 s timeout as a sleep.
- Exit code 0 if it closes within 10 s, otherwise 1.

**Run 2**, the same image started as `sh -c "node server.js; echo exited"`:
1. The shell is PID 1 and receives the SIGTERM.
2. The container stops within a second.
3. Exit code 0.
4. Node runs as the shell's child, never receives SIGTERM, and the shutdown handler never runs.

## Setup

- Docker Desktop 28.3.0 on macOS, arm64.
- The image was built from `app/Dockerfile` on `node:26-alpine3.24` (Node 26.13.1), before the final
  stage moved to distroless. Alpine has a shell, so run 2 is possible.
- Alpine's `/bin/sh` is BusyBox `ash`. No busybox image is involved: BusyBox is Alpine's base
  userland. Checked on the same base image:

  ```sh
  $ docker run --rm --entrypoint sh node:26-alpine3.24 -c 'ls -l /bin/sh; /bin/sh --help | head -1'
  lrwxrwxrwx    1 root     root    12 Nov  5 09:19 /bin/sh -> /bin/busybox
  BusyBox v1.37.0 (2026-01-10 15:38:28 UTC) multi-call binary.
  ```

- MongoDB (`mongo:8`) and the app on a user-defined network, `notes-net`. The app connects to
  `notes-mongo:27017`.
- For each run: wait for `connected to mongo` in the logs, then:
  ```sh
  time docker stop <container>
  docker inspect <container> --format '{{.State.ExitCode}}'
  docker logs <container> | tail -3
  ```

## What happened

| | Run 1: exec form | Run 2: `sh -c` wrapper |
|---|---|---|
| PID 1 | `node` | `sh` (BusyBox `ash`, Alpine's `/bin/sh`), with node as its child |
| `docker stop`, wall time (`total`) | **0.272 s** | **10.113 s** |
| Exit code | **0** | **137** (128 + 9: SIGKILL) |
| Last log line | `SIGTERM received, draining` | `connected to mongo` |
| `echo exited` ran | n/a | no |

**Run 1.**
- Node was PID 1 and had a SIGTERM handler, so it drained and exited in a quarter of a second.
- The 10 s timeout isn't a sleep. It's a watchdog that fires only if draining hangs, and `.unref()`
  stops it from holding the process open.
- My prediction was wrong on duration.
- If the drain had hung, the exit code would have been 137, not 1. Docker's own 10 s deadline and
  the app's 10 s watchdog start at almost the same moment, and Docker's usually fires first.
- Under Kubernetes' 30 s default grace period, the watchdog fires first and the exit code is 1.
- A watchdog has to be shorter than the platform's grace period, or it never gets to run.

**Run 2.** My prediction was right on who gets the signal and on node never seeing it. It was wrong
on the time and the exit code.
- Docker sends SIGTERM only to the container's PID 1.
- The kernel treats PID 1 specially. For an ordinary process, a signal with no handler gets its
  default action, and for SIGTERM that's terminate. For PID 1, the kernel **drops** any signal it
  has no handler for.
- BusyBox `ash` installs no SIGTERM handler and doesn't forward signals to its children, so the
  signal was discarded. Nothing happened.
- Docker waited its default 10 s (`docker stop -t`), then sent SIGKILL, which can't be caught.
- Killing PID 1 kills every process in the container. Node died mid-flight: no drain, no MongoDB
  disconnect, and the shell never reached `echo exited`.

## Consequence

**Measured here:** shutdown took 10.1 s instead of 0.3 s, and ended in SIGKILL.

**In Kubernetes (inferred, not yet run on a cluster):** the kubelet signals PID 1 the same way. Its
deadline is the pod's `terminationGracePeriodSeconds`, 30 s by default.
- **Every pod termination lasts the full 30 s and ends in SIGKILL.** That covers every rollout,
  scale-down and node drain, instead of under 1 s each.
- **Users get errors on every deploy:**
  - The pod leaves the Service's endpoints when its deletion starts, so new connections stop
    arriving within seconds.
  - But node never closes its idle keep-alive connections, so a proxy or load balancer holding one
    can keep sending requests for the full 30 s.
  - Any request in flight at the SIGKILL is reset. The caller sees a connection reset or a 502.
- **Node drains wait for it:**
  - A managed node group upgrade drains nodes one at a time, about 30 s extra per node. That's about
    1 minute for this cluster's 2 nodes.
  - Terminating pods keep their CPU and memory requests until they're gone, which can hold back
    replacement pods on a full node.
- **MongoDB connections are dropped without a clean close.**
- **To check on Vagrant:** whether the Deployment's rollout waits for the terminating pods. A
  Deployment normally moves on without waiting, so the cost would be the lingering pods and the cut
  requests, not a slower rollout.

## The fix

- **Make the app PID 1:** exec-form `CMD` or `ENTRYPOINT`, never shell form.
- **In a wrapper script, end with `exec node server.js`,** so the shell replaces itself with node
  instead of staying as its parent.
- **Or run a small init as PID 1** that forwards signals and reaps zombies:
  - `docker run --init`, or tini in the image.
  - Kubernetes has no `--init`, so it has to be in the image.
- **The app still needs its own SIGTERM handler.** Node as PID 1 with no handler ignores SIGTERM
  exactly the way `sh` did.
- **What this repo does:** exec-form `CMD` on a distroless base. Distroless has no shell, so a
  wrapper can't be added by accident.

## How an attacker could abuse it

- **Deleting a compromised pod isn't instant containment.**
  - A process that ignores SIGTERM keeps running until the grace period ends, with its network
    access and credentials intact. That's 30 s by default, or minutes where a team raised it for long
    drains.
  - That's enough time to finish sending data out.
  - An attacker with code execution can trap SIGTERM themselves, so a correct image doesn't close
    this.
  - Contain first: cut the pod's network with a deny-all NetworkPolicy on its labels, and revoke its
    credentials. Then delete it.
  - `--grace-period=0 --force` removes the Pod object without waiting for the kubelet to confirm the
    containers are gone. It doesn't prove the process has stopped.
- **Slow terminations slow down a security fix.** Replacing nodes to ship a patched AMI waits on
  every drain, so the vulnerable nodes stay in service longer.
