# Zero-downtime patching

Kubernetes nodes need operating system patches, and patches often need a reboot. Rebooting a node that is still receiving traffic causes errors for users.

This project patches a k3s cluster one node at a time while a load test keeps sending requests, and counts how many of them fail.

**Status:** work in progress. The lab installs and serves the application. The patching itself is not written yet.

## Lab

| Machine | Role |
|---|---|
| `lb` | HAProxy, in front of the application and the Kubernetes API |
| `n1`, `n2`, `n3` | k3s servers with embedded etcd, also running the application |

```sh
make up      # create the machines, install everything and check it
make down    # delete the machines
```

You need [Lima](https://lima-vm.io) 2.0 or newer, Python 3.13 or newer, and about 7 GB of free memory. The lab is built from scratch on a GitHub runner with every change; it has not been tried on macOS yet.

## Planned patching flow

Ansible takes each node out of HAProxy, drains it, patches it, checks it and puts it back. If a patched node does not come back healthy, the run stops and the node stays out of traffic.

## Known limitation

HAProxy runs on a single machine, so it is a single point of failure.
