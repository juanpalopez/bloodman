---
title: For people who write Blood
description: "What a container runtime in Blood looks like: calls to Linux, errors with a sentence, rules that are tested without root."
order: 120
group: Know it
---

# For people who write Blood

Bloodman is a system program of about 9,400 lines of Blood, without C code of its own. Its one package is `yaml`, from the Blood project. These are the parts worth reading if you write one too. Everything here is from the source, shortened in places.

## Call Linux directly

The C library's functions are declared in one `extern service`. With `fails { std.os.Errno }`, a call that returns -1 becomes an error with its `errno`:

```blood
pub extern service Linux {
    priv fn c_fork() -> i32 fails { std.os.Errno } = "fork";
    priv fn c_unshare(flags: i32) -> i32 fails { std.os.Errno } = "unshare";
    priv fn c_read(fd: i32, mut buf: [u8]) -> i64 fails { std.os.Errno } = "read";
}
```

Each name must also be in the `ffi` list of [package.blood](../package.blood), so that file shows which C functions Bloodman calls itself. Calls that the C library has no function for go through `syscall`. See [sys/linux.blood](../sys/linux.blood).

## Say what went wrong

An `errno` alone helps nobody. One small function gives each failed call a sentence of its own, and the rest of the program only knows the error `Trouble`:

```blood
priv fn told<T>(doing: str, move got: Result<T, std.os.Errno>) -> T fails { Trouble } {
    match move got {
        .Ok(n) => n,
        .Err(e) => fail trouble("${doing}: ${why(e.code)}"),
    }
}

pub fn fork_now() -> i32 needs { System } fails { Trouble } { told("fork", try Linux.c_fork())? }
```

## Decide first, then act

A container runtime needs a real kernel, and root for much of it. Its decisions don't. What becomes a mount flag, which host is allowed, and what goes into which cgroup file are functions without `needs`, so their tests touch nothing:

```blood
test "limits are written in the words of both kinds of cgroup" {
    let r = Resources { memory: .Some(Memory { limit: .Some(1048576) }), pids: .Some(Pids { limit: .Some(-1) }) }
    let two = cgroup_writes(r, true)
    assert two.any({ w => w.1 == "memory.max" && w.2 == "1048576" })
    assert two.any({ w => w.1 == "pids.max" && w.2 == "max" })
}
```

The cgroup code is in [runtime/cgroups.blood](../runtime/cgroups.blood), and the rules for hosts are in [sandbox/policy.blood](../sandbox/policy.blood).

## Write a program for the kernel

The system call filter is a small program that the kernel runs. `compile_seccomp` turns the rules of a container into one, with a binary search over the call numbers. Other runtimes use the C library libseccomp for this. The tests run the result in a small interpreter:

```blood
let code = compile_seccomp(s, false)?
assert run_filter(code, X86, 83, []) == 0x5000d     // mkdir: permission denied
assert run_filter(code, X86, 84, []) == 0x7fff0000  // rmdir: allowed
```

See [oci/seccomp.blood](../oci/seccomp.blood).

## Read a stream once

Image layers are compressed archives. [image/layer.blood](../image/layer.blood) reads one in pieces of 64 KB, and in the same pass it decompresses, unpacks and computes the SHA-256. Files are opened relative to the layer's directory, so a name in the archive can't lead out of it.

## Test it for real

`blood test` needs only the compiler. The scripts in [e2e](https://github.com/juanpalopez/bloodman/tree/main/e2e) start real containers and sandboxes. One gives the same commands to Bloodman and to Docker, and compares the answers.

## Every type and function

The [reference](bloodman) is made from the source. The [layers and folders](how-it-works.md#the-source) say where to start.
