# 002: What happens to a database on node-local storage when its node is drained?

2026-12-31. Found in the break step of the Argo CD unit (plan week 12).

## The question

MongoDB runs as a one-replica StatefulSet, and its volume lives on one node's disk. If I drain that
node, as I would for an upgrade, where does the pod go, what happens to the data, how long is the
database down, and what does Argo CD show?

## Prediction (written before running)

1. The pod gets placed on `worker1` or `worker3` and stays `Pending` there.
2. The data stays on `worker2`.
3. The database is down until `worker2` is ready again and I delete the pending pod.
4. Argo CD shows the app as unhealthy.

## Setup

- A Vagrant cluster on Kubernetes 1.36.3: one control plane and three workers, arm64.
- Argo CD v3.6.7 syncs `argocd/deploy/mongodb` from this repo, with `prune` and `selfHeal` on.
- MongoDB 8.3.18, one replica, on `worker2`. Its 5 GiB volume uses the `local-path` storage class,
  which stores the data in a directory on the node. There is no PodDisruptionBudget (PDB).
- Before the drain I inserted a test record, `6b362a28d62a926d82aa1ca6`, to check the data afterwards.
- A loop printed the pod's status every 2 seconds:

  ```sh
  while true; do
    echo "$(date +%T) $(kubectl -n notes get pod mongodb-0 -o wide --no-headers 2>&1)"; sleep 2
  done
  ```

- The break, then the recovery:

  ```sh
  kubectl drain worker2 --ignore-daemonsets --delete-emptydir-data
  kubectl uncordon worker2
  ```

## What happened

| Time | Event |
|---|---|
| 15:56:35 | Pod evicted; its replacement is created and stays `Pending` |
| 15:59:21 | I uncordon `worker2`; the pod is scheduled there within about a second |
| 15:59:32 | Pod is `1/1` |

**The database was down for 2 min 57 s.** Recovery took 11 s of that, and at least 10 s of it was the
readiness probe's initial delay. The other 2 min 46 s was spent waiting for me to uncordon the node.

**1. Half right.** The pod was `Pending`, but it was never placed on another node: its `NODE` column
said `<none>`. The scheduler's message accounts for all four nodes:

```
0/4 nodes are available: 1 node(s) had untolerated taint(s), 1 node(s) were unschedulable,
2 node(s) didn't match PersistentVolume's node affinity.
```

- The untolerated taint is the control plane, and the unschedulable node is `worker2`.
- `worker1` and `worker3` were healthy, but a `local-path` volume carries a node affinity for the node
  that holds its data. The scheduler won't place the pod anywhere else.

**2. Right.** The test record was still there after the recovery.

**3. Half right.** The database was down until `worker2` came back, but I didn't have to delete
anything. The scheduler retried the pending pod by itself.

**4. Wrong.** Argo CD showed `Progressing`, the status it also shows during a normal rollout, and
`Synced` next to it. The cluster still matched Git, so `selfHeal` had nothing to fix. It looked like
progress while the database was down.

## Consequence

**Measured here:** 2 min 57 s without a database. The outage lasts as long as the node is away, so a
slow upgrade means a long outage. If the node never comes back, the data is lost with it.

**For users of the notes app (inferred from its code; it wasn't deployed yet):**
- `/readyz` returns 503 while MongoDB is down, so every notes pod goes unready and the Service has
  nowhere to send traffic. Users get a 503 from the ingress in front, or a connection error without one.
- **The whole site goes down, not just the notes.** The same process serves the web page and the API,
  so the page disappears too, although it doesn't need the database. Splitting the UI from the API
  would keep the page up and limit the failure to the part that needs MongoDB.
- A notes pod that starts during the outage exits, because its first MongoDB connection fails. It then
  restarts with a growing delay, so it can come back later than the database does.

**Nothing would have told me.** The drain gave no warning that it was taking down a database, and an
alert on `Degraded` would not have fired.

## The fix

- **Detect it.** Alert when an app stays `Progressing` for longer than a normal rollout takes. Argo CD
  exports this as `argocd_app_info{health_status="Progressing"}`. An alert on the StatefulSet having
  fewer ready replicas than it wants is more direct. Both belong to the observability stage and
  aren't built yet.
- **Stop it from happening silently.** A PDB with `minAvailable: 1` makes `kubectl drain` refuse to
  evict the only replica. The drain then blocks until someone decides to take the downtime. That's the
  next game day.
- **Survive losing a node.** Neither of those keeps the database up. That takes a three-member replica
  set with each member on its own node, or a managed database.
- **EBS on EKS only partly helps.** The volume can move to another node, but only in the same
  availability zone. If no node there has room, the pod is stuck in `Pending` in the same way.
- **Recover faster once the node is back.** The readiness probe had `initialDelaySeconds: 10`, so every
  restart waited at least 10 s even if MongoDB was already up. A readiness probe that fails during
  startup does no harm, so the delay protected nothing and I removed it. Restarting the pod on the same
  node afterwards, it was ready within 2 s of being created, down from 11 s.

## How an attacker could abuse it

I reasoned this part through and didn't test it.

- **`get` and `patch` on `nodes` is enough.** With those, someone can put a `NoExecute` taint on
  `worker2`. Kubernetes then removes every pod that doesn't tolerate the taint, and the same taint
  keeps the database from being scheduled back.
- **It needs no permissions on pods or on the `notes` namespace,** so a role that looks like harmless
  node maintenance can take the database down.
- **A PDB probably wouldn't stop it.** PDBs apply to the eviction API, which `kubectl drain` uses. Taint
  removal [deletes the pods](https://kubernetes.io/docs/concepts/workloads/pods/disruptions/) instead.
- **Argo CD wouldn't flag it.** Nodes aren't in Git, so a new taint isn't drift. The app would show the
  same `Synced` and `Progressing` as in this run.
- **What helps:** give `patch` on `nodes` only to the few identities that need it, and alert on node
  taint changes in the API server's audit log, which also records who made them.
