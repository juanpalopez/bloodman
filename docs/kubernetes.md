---
title: Use it under Kubernetes and Nomad
description: "Bloodman as the runtime of a cluster's containers, with K3s, containerd or Nomad."
order: 52
group: Use Bloodman
---

# Use it under Kubernetes and Nomad

A cluster's nodes start containers through `runc`, as Docker does. Bloodman can take that place on every node, for all pods or for those you choose. Bloodman's sandboxes are not available this way. Pods stay ordinary containers.

On each node, [install Bloodman](install.md) and give it a link with the name that makes it take `runc`'s command line:

```bash
sudo ln -s /usr/local/bin/bloodman /usr/local/bin/bloodman-runc
```

## K3s

Tell K3s's containerd about it in `/var/lib/rancher/k3s/agent/etc/containerd/config-v3.toml.d/bloodman.toml`:

```toml
version = 3

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman]
runtime_type = "io.containerd.runc.v2"

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman.options]
BinaryName = "/usr/local/bin/bloodman-runc"
SystemdCgroup = true
```

`SystemdCgroup` must be what K3s uses for `runc`. Look in `config.toml`, which K3s writes one directory up. Then restart K3s on the node:

```bash
sudo systemctl restart k3s
```

With another containerd 2, the same lines go into `/etc/containerd/config.toml`.

## Choose it for a pod

Give the runtime a name in the cluster, once:

```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: bloodman
handler: bloodman
```

Then name it in a pod, or in the template of a deployment or job:

```yaml
spec:
  runtimeClassName: bloodman
```

To use it for every pod that names no other, add this to `bloodman.toml`:

```toml
[plugins.'io.containerd.cri.v1.runtime'.containerd]
default_runtime_name = "bloodman"
```

## Nomad

Nomad runs containers through Docker. First [add Bloodman to Docker](docker.md#set-it-up), and then allow it in the configuration of each Nomad client:

```hcl
plugin "docker" {
  config {
    allow_runtimes = ["runc", "bloodman"]
  }
}
```

Name it in the `config` of a task:

```hcl
config {
  image   = "nginx:alpine"
  runtime = "bloodman"
}
```

## What we tested

On 1 January 2027 we compared Bloodman with `runc` on a cluster of one node, with K3s 1.37.4 and cgroup v1:

- **Kubernetes' conformance tests:** with Bloodman for every container, 458 of the 462 tests passed. The other four failed in the same way with `runc`. Three of them need a second node or an image we could not download, and one is about how the cluster forwards UDP.
- **Our own 30 checks**, also with cgroup v2: services, probes, limits, volumes, `kubectl exec`, jobs and rolling updates gave the same answers.
- **Nomad 2.1.1**, also with cgroup v2: 23 checks of service and batch jobs, limits, `nomad alloc exec`, restarts and updates gave the same answers.

This is not a certified Kubernetes distribution, and we have not run a cluster for longer than these tests. Clusters of several nodes and without root are untested.

You can run the tests on your own. They start a cluster of one node and remove it again:

```bash
sudo bash e2e/kubernetes.sh out/bloodman path/to/k3s
sudo bash e2e/nomad.sh out/bloodman path/to/nomad
```
