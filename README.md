# Zero-downtime patching

Kubernetes nodes need operating system patches, and patches often need a reboot. Rebooting a node that is still receiving traffic causes errors for users.

This project patches a three-node k3s cluster one node at a time while a load test sends 50 requests per second, and counts how many of them are lost. A run only passes if none are.

## Results

Measured on commit [`061a1da`](https://github.com/apujola/zero-downtime-patching/commit/061a1da) in [one GitHub Actions run](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796), with a new lab for each row of the first table. These are all the results of that run.

`before` reboots the nodes with no preparation. `after` patches and reboots them in order.

| Run | Requests | Failed | Not sent | Seconds | Nodes patched |
|---|---|---|---|---|---|
| [before 1](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531278) | 10,140 | 537 | 21 | 203 | - |
| [before 2](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531456) | 8,708 | 499 | 3 | 174 | - |
| [before 3](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531548) | 12,827 | 104 | 21 | 257 | - |
| [after 1](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872530932) | 55,224 | 0 | 0 | 1,105 | 3 of 3 |
| [after 2](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531533) | 28,147 | 0 | 0 | 563 | 3 of 3 |
| [after 3](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531491) | 28,509 | 0 | 0 | 570 | 3 of 3 |

Each node received 161 package upgrades. "Not sent" counts requests that the load test could not start on time because too many others were waiting.

The failed-node test stops Kubernetes from starting on `n2` after its reboot:

| Run | Requests | Failed | Not sent | Seconds |
|---|---|---|---|---|
| [n2 does not come back](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531483) | 27,321 | 0 | 0 | 546 |
| [second run, after the repair](https://github.com/apujola/zero-downtime-patching/actions/runs/51122776796/job/157872531483) | 15,260 | 0 | 0 | 305 |

- The run patched `n1`, stopped at `n2` and did not touch `n3`.
- `n2` stayed out of traffic, also after HAProxy reloaded.
- After the repair, the second run started with `n2` and finished with all three nodes in service.

This shows no lost requests in these runs. It does not prove that none can ever be lost. Durations vary because GitHub assigns runners with different processors.

## How it works

```mermaid
flowchart LR
  load[Load test] --> lb[HAProxy]
  lb --> n1
  lb --> n2
  lb --> n3
```

HAProxy sits in front of the application and the Kubernetes API. `n1`, `n2` and `n3` are k3s servers with embedded etcd, and also run the application.

For each node, [`playbooks/patch.yml`](playbooks/patch.yml):

1. Checks that the rest of the cluster is healthy. This includes a request to every replica from every node.
2. Takes the node out of HAProxy, letting requests in progress finish.
3. Moves the application to the other nodes.
4. Installs the pending patches and reboots.
5. Checks Kubernetes and the application on that node.
6. Puts the node back.

After the last node it checks the whole cluster again.

If a step fails, the run stops and the node stays out of traffic. Running it again starts with that node, and only if the others are healthy.

## Run it

You need [Lima](https://lima-vm.io) 2.0 or newer, k6, jq, Python 3.13 or newer, and about 7 GB of free memory.

```sh
make up            # create four virtual machines, install everything and check it
make before        # reboot the nodes with no preparation
make down up       # start again with a new lab
make after         # patch the nodes in order; fails if a request is lost or a node is not patched
make test-failure  # one node does not come back, is repaired, and the run continues
make down          # delete the machines
```

Use a new lab for each case. The reason is below.

All the results come from GitHub runners. The lab has not been tried on macOS yet.

## What went wrong

**The patching only worked after `before`.** With a new lab for each case, [all three `after` runs stopped at the first node](https://github.com/apujola/zero-downtime-patching/actions/runs/51107606131). They lost no requests, but patched nothing.

- The playbook waited for every connection through HAProxy to close. `n2` and `n3` join the cluster through HAProxy, and [each keeps that connection open](https://github.com/apujola/zero-downtime-patching/actions/runs/51114172068), so the wait never ended.
- Until then, every `after` had run in the same lab as `before`. Its abrupt reboots had already closed those connections, which hid the problem.
- The playbook now waits for the application only. For the API, it puts the node in maintenance and then closes the connections, so they reconnect to another node.
- `make after` also checks now that the run patched and rebooted all three nodes. Losing no requests is not enough.

**One lost request in 26,205.** The first strict `after` run failed because of [a single request](https://github.com/apujola/zero-downtime-patching/actions/runs/51091471017), nine seconds before the patching began.

- The first theory was that Kubernetes still listed a replica that had stopped answering. That does happen for about 45 seconds after an abrupt reboot, and the cluster check now covers it. But [reproducing the failure](https://github.com/apujola/zero-downtime-patching/actions/runs/51101790673) showed that every replica was already answering when requests were lost.
- [A packet capture](https://github.com/apujola/zero-downtime-patching/actions/runs/51107622815) found the cause. During an abrupt reboot, the other nodes remember connections to a replica that no longer exists. If HAProxy reuses the same source port soon after, the node sends the new connection to the old address, and nothing answers. Both requests lost in that capture matched one of those old entries.
- It was left over from `before`, not caused by the patching. The original request was not captured, but it failed in the same way. Each case now runs in its own lab.

## Limits

- HAProxy runs on a single machine, so it is a single point of failure.
- A node in maintenance stays out when HAProxy reloads, but not when it restarts completely. A restart puts every node back.
- Running it again after a failure also reboots the nodes that were already patched.
- The application is a small stateless service. A database would need more care.
