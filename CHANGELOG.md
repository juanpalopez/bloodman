# Changelog

What changed for people who use Bloodman. The notes of a release are its part of this file.

## Unreleased

- **Compose:** `bloodman compose` starts the services of a `compose.yaml` together, with networks, health checks, restart rules, `build` and `push`.
- **YAML:** `run` and `sandbox run` take their options from a file with `--file`, and lists can be printed with `--yaml`.
- **Networks and ports:** networks with names, where containers find each other by name, and published UDP ports.
- **Events, health checks, restart rules** and commands for volumes.
- **Kubernetes and Nomad:** tested as the runtime of both. See [Use it under Kubernetes and Nomad](docs/kubernetes.md).

## [0.1.0]

The first version: containers from any registry, agent sandboxes in virtual machines, and the command line of `runc`. It runs on Linux and on Macs with Apple silicon. Bloodman has had no security review and isn't ready for hostile code.
