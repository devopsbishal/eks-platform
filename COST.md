# Cost

What the platform costs to run, in `us-east-1`. The cluster is applied for a session and destroyed
at the end of it, so the per-hour figure is the one that matters. On-demand rates; check the AWS
pricing pages before relying on them.

## Per hour, everything up

| Item | $/h | $/month if left running (730 h) |
|---|---|---|
| EKS control plane, standard support | 0.10 | 73.00 |
| NAT gateway + its Elastic IP | 0.05 | 36.50 |
| 2 × `t4g.large` nodes, On-Demand ($0.0672 each) | 0.134 | 98.11 |
| Control-plane logs (`audit`, `authenticator`) | ≈ 0.023 (≈ 45–50 MB/h) | ≈ 17 |
| **Total** | **≈ 0.31** | **≈ 225** |

Not included: NAT data processing ($0.045/GB), EBS (2 × 20 GiB, small) and T4g surplus CPU credits
under sustained load.

- The $30/month budget covers about four days of the cluster left running. One NAT gateway left
  up for a month costs more than the budget on its own.
- The log rate was measured while creating the cluster and running `kubectl` against it, which is
  the noisy part. An idle cluster logs less, so treat it as an upper bound. Even so, `audit` logs
  on an always-on cluster cost more than half the budget.

## Runs

| Date | What was up | Run time | Cost (estimate) |
|---|---|---|---|
| 2026-11-17 | VPC with one NAT gateway, for the AZ-reorder break | pending (CloudTrail `CreateNatGateway`) | pending |
| 2026-11-25 | VPC + EKS + 2 nodes: demo, NAT-route break, destroy | 20:26:45 → 21:37:50 (+0545), 1 h 11 min. NAT exactly 59 min 09 s | ≈ $0.32 |

The 2026-11-25 estimate breaks down as follows:

| Item | Cost |
|---|---|
| NAT + EIP, $0.05/h × 0.99 h | $0.049 |
| Control plane, ≤ $0.10/h × 1.19 h | ≤ $0.119 |
| Nodes, ≈ 2 × $0.0672/h × 0.9 h | ≈ $0.121 |
| Logs, 38,889,614 bytes (0.036 GiB) × the vended-logs rate | ≈ $0.02 |

The estimate is run time × the hourly rates; AWS's billing granularity can round some items up.
Replace it with the Cost Explorer figure once it appears.
