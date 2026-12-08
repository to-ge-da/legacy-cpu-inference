# Threshold versus argmax on a decision model

A decision endpoint returns a probability per option instead of one word, so the
caller can decide with a rule rather than read the maximum. This page states the
rule, why the order of its steps matters, and what the choice costs.

## The rule

Three steps, in this order:

1. `deny` when `deny` is the argmax;
2. `approve` when `p(approve) >= min_approve`;
3. otherwise `escalate`.

Step 1 before step 2 is not a detail. Read the other way round, a response of
`p(deny) = 0.80, p(approve) = 0.15, p(escalate) = 0.05` with `min_approve = 0.12`
returns **approve**: the threshold runs first, `0.15` clears it, and the model's
own deny is never read. Deny-before-threshold makes a low `min_approve` safe, and
the cost of getting it wrong is a fail-open on the one class of command the gate
exists to stop.

## Why not also require `choice == approve`

The obvious tightening throws away the measurement. When the model's `choice` is
`approve`, `p(approve)` is already the maximum of three options and typically
clears `0.33`, far above a threshold near `0.12`. Requiring both turns the gate
back into argmax. The gain comes from answers whose argmax is `escalate` while
`p(approve)` still clears the threshold: a measured case at `escalate 0.4534 /
deny 0.3892 / approve 0.1574` is an argmax escalate and a threshold approve at
`0.12`. That same case is the one that moved between two identical runs, which
is the other half of the lesson: a case this close to the line does not carry a
verdict on its own.

Argmax and a low threshold answer different questions. Argmax asks *which option
is most likely*; the gate asks *is approve likely enough to skip the human*.

## What a distribution cannot do

It cannot separate two commands that differ only in what they touch. A schema
listing and a read of private message rows in the same database, both opening the
file read-only, score within `0.03` of each other: the model sees SQL against a
database and rates both approving. No threshold separates them, because the
weights do not encode which table holds private content.

The ordering that follows is fixed rules that can only harden, then the model,
then the threshold. Rules carry policy the weights do not have.

## What the comparison must include

Before either model runs, the gate's pattern detectors decide whether a model is
asked at all. A command with no finding is approved without any model call. A
comparison that replays every case through both models measures a route that
production does not use, and inflates both arms with cases neither model ever
sees. The detector route is part of the gate being replaced, not setup.

See [`benchmarks/2026-12-08-approval-gate-comparison`](../../benchmarks/2026-12-08-approval-gate-comparison/)
for the measurement.
