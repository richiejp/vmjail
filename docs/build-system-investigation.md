# Development build-system investigation

This report compares the current Nix build, native language tools, Bazel and
Buck2 for vmjail's development loop. It does not propose replacing the clean,
reproducible Nix release build. The immediate problem is that editing one
component should update a mutable development artifact without realizing a new
copy of every unrelated component in the Nix store.

The required mutable directories are not a new facility: builds run normally
inside `nix develop` already keep files in the checkout and use the user's Go
and Cargo caches. Nix supplies the pinned tools and libraries; it does not
sandbox or discard commands run at that prompt. The problem is that the
current `make dev` does not build most vendored components that way:
`build-artefacts` calls six `nix build` derivations, whose builds occur in clean
sandboxes and whose results are immutable store paths. The default dev shell
also lacks the Rust/Cargo, Autotools and static-library inputs required to run
those upstream builds directly.

## Current build and measured costs

The repository is already halfway to a useful split:

- `go build` writes vmjail's Go executables to `bin/` and uses Go's package
  cache.
- Nix independently produces the kernel, Cloud Hypervisor, virtiofsd, crun and
  u-root inputs. `make build-artefacts` invokes Nix six times and creates
  symlinks in `bin/`.
- `make build-initramfs` builds the guest agent and assembles a local
  `initramfs.cpio`.
- the release package stages the large runtime artifacts into `//go:embed` so
  the result is one self-contained executable.

Warm measurements in the current development shell were:

| Operation | Elapsed time | Observation |
| --- | ---: | --- |
| `go build ./cmd/vmjail` | 0.341 s | Go's existing incremental cache is already effective. |
| Resolve all six cached Nix artifacts | 8.361 s | Nothing compiled; repeated evaluation/process startup dominated. |
| `make build-initramfs` | 3.846 s | Rebuilt the agent, resolved cached artifacts and assembled cpio. |

`bin/` was 117 MiB, mostly binaries and links to store outputs. The local Go
cache was 2.8 GiB and the Cargo cache 703 MiB. Caches necessarily consume
space, but a mutable native build directory reuses objects in place; an
immutable Nix output creates a new store path whenever an input changes. The
embedded release also makes an ordinary Go edit create another output
containing copies of the kernel, initramfs and VMM. That is desirable for a
release, but a poor daily development path.

## What should build each component

| Component | Development build | Incremental unit | Notes |
| --- | --- | --- | --- |
| vmjail host code | native `go build` | Go package | Keep the existing Go build cache. |
| guest agent and u-root | native Go tools | Go package | Reassemble cpio only when its inputs change. |
| Linux | Kbuild with persistent `O=build/dev/linux` | object/config dependency | Kbuild already knows how to rebuild only affected objects. |
| Cloud Hypervisor | Cargo with a persistent target directory | Rust crate/codegen unit | Do not discard `target/` after each edit. |
| virtiofsd | Cargo with a persistent target directory | Rust crate/codegen unit | Its C dependencies still come from the pinned toolchain. |
| crun | one configured out-of-tree build directory, then Make | C object | Re-run configure only when its inputs change. |
| release executable | Nix | complete clean derivation | Preserve reproducibility and embedded assets. |

[Go's build cache](https://pkg.go.dev/cmd/go) already fingerprints source,
compiler and options and removes old entries automatically. Cargo supports
[incremental compilation](https://doc.rust-lang.org/cargo/reference/profiles.html),
and Kbuild explicitly supports a persistent
[`KBUILD_OUTPUT`/`O=` directory](https://docs.kernel.org/kbuild/kbuild.html).
These native dependency graphs are more detailed than wrapping an entire
foreign project in a single build-system action.

[`sccache`](https://github.com/mozilla/sccache) can add bounded local or shared
compiler caching for Rust and C/C++. It complements Kbuild and crun and can be
used as Cargo's `RUSTC_WRAPPER`. Cargo incremental compilation and sccache are
different modes for a workspace crate: sccache cannot cache Rust crates built
incrementally. Prefer Cargo incremental for the fastest single-developer edit
loop; use `CARGO_INCREMENTAL=0` with sccache when reuse across checkouts or CI
workers is more valuable. Go should retain its own cache rather than being
forced into this cache.

No Go-native orchestrator provides Bazel's one cross-language action cache.
[Mage](https://magefile.org/) is nevertheless a good fit if Make becomes hard
to maintain: build logic and dependency ordering are Go code, while Go,
Cargo, Kbuild and Make retain their own fine-grained caches. Mage itself is not
a compiler cache. The current Makefile can achieve the same result with real
file/stamp dependencies instead of phony targets, so adopting Mage is optional.

## Bazel

Bazel provides a persistent analysis server and a content-addressed local or
[remote action cache](https://bazel.build/remote/caching). `rules_go` and
Gazelle can model the Go graph, `rules_rust` can model Rust crates, and
`rules_foreign_cc` can invoke configure/Make projects. Nixpkgs can package a
Bazel build with `buildBazelPackage`.

That does not make this repository incrementally built merely by putting a
`bazel build` command around each subproject:

- `rules_go` replaces the Go command's graph with Bazel targets. It is capable,
  but the current warm Go build is already 0.34 seconds.
- Cloud Hypervisor and virtiofsd would need their Cargo workspaces, build
  scripts, generated sources and static C libraries represented and maintained
  in Bazel.
- a `rules_foreign_cc` configure/Make target is normally one coarse action. If
  it is invalidated, crun's internal object-level incrementality is lost unless
  crun is ported to native Bazel C targets.
- a generic Kbuild wrapper is likewise one coarse action. Android's
  [Kleaf](https://source.android.com/docs/setup/build/building-kernels) proves
  that Bazel can model kernel builds, but adopting an Android-oriented kernel
  framework here would be a substantial project.

The strong reason to accept that migration is a shared remote action cache or
remote execution used by a team and CI. Nix packaging of the result remains
possible, but a clean Nix sandbox will not automatically reuse a developer's
interactive Bazel cache. Development would also retain a large Bazel cache in
addition to the Nix store and language caches.

## Buck2

Buck2 has Go, Rust and C/C++ rules in its public prelude, file watching, a
persistent dependency engine, and remote caching/execution using the Bazel
[Remote Execution API](https://buck2.build/docs/users/remote_execution/).
Go modules require generated or maintained BUCK targets; Buck2 recommends
[`gobuckify`](https://buck2.build/docs/users/languages/go/third_party_packages/)
for third-party packages.

Its particularly relevant feature is
[incremental actions](https://buck2.build/docs/rule_authors/incremental_actions/).
An action may retain its previous output and update it, so a custom rule could
keep a Kbuild output tree or configured crun build directory across builds.
That is a better fit for these foreign projects than an ordinary clean Bazel
action. It is not automatic: our rule must maintain input metadata, remove
stale state and recover correctly after failed actions. A mistake can trade
hermetic correctness for apparent speed.

Buck2 is the more interesting experiment for vmjail, but not presently the
safer wholesale migration. Its own
[README](https://github.com/facebook/buck2/blob/main/README.md) warns that it
does not publish stable releases and that external users should expect rough
terrain. Its public toolchains, documentation and third-party rule ecosystem
are less mature than Bazel's, and vmjail would own important custom rules.

## Dagger and other alternatives

Dagger has a Go SDK and BuildKit-backed content caching, but it caches
container steps and filesystem values. It does not expose Cargo-, C-object- or
Kbuild-level incrementality unless those native persistent caches are mounted
and managed too. It also adds a daemon/container boundary around KVM, cgroups
and user namespaces, which are central to vmjail's tests. It is a stronger CI
pipeline option than a local compiler replacement.

Task can skip commands using input/output checksums, but is YAML rather than Go
and still delegates compilation and caching to the language tools. Neither it
nor Mage creates a unified remote CAS.

## Recommended development layout

Keep Nix as the pinned tool provider and release packager, and make native
incremental builds the default development path:

```text
build/dev/
  linux/                  persistent Kbuild output
  cargo/cloud-hypervisor/ persistent Cargo target
  cargo/virtiofsd/        persistent Cargo target
  crun/                   configured C build tree
  bundle/                 inputs staged for the final Go link
  current/
    vmjail                 self-contained development executable
```

The development shell now inherits the Rust/Cargo, Autotools/static-library and
kernel inputs from the existing component derivations. It pins tools without
building project sources. If root-flake evaluation itself
continues to add large source snapshots to the store, a small toolchain-only
flake under `nix/devshell/` can isolate the shell from the project build graph.
That should be justified with store-path measurements before adding another
flake.

The implemented development build produces a fully bundled executable,
matching the release's runtime shape. A stable symlink can point directly to
it:

```sh
ln -s /path/to/vmjail/build/dev/current/vmjail ~/.local/bin/vmjail
```

continues to work as `current` is atomically replaced. Codex and an interactive
shell can both point at `~/.local/bin/vmjail`; no Nix-store executable needs to
be retained as a GC root. The Go link must run when an embedded artifact
changes, but the kernel, VMM, virtiofsd, crun and u-root builds remain
independently incremental. The build does not manage this user-owned symlink.
Loose sibling-artifact discovery is deferred.

The included fragments under `make/dev/` keep one non-recursive top-level Make
graph while entering each upstream native build graph directly. Cargo, Kbuild,
Go and crun's generated Makefiles already track their source inputs and build
commands; duplicating that information in repository-wide fingerprints proved
both slower and less accurate. Each component now publishes through a
temporary file and replaces its stable artifact only when the bytes differ.
Unchanged mtimes prevent needless initramfs assembly while failed builds cannot
publish partial outputs.

Kernel configuration is a generated target of the upstream tiny/KVM configs
and vmjail fragments. crun records only its configure arguments and relevant
environment because Autotools-generated Makefiles do not track changed
configuration flags. Cargo and Go consume their build environment directly on
every invocation.

Measured on 2026-11-24, timing `make dev` inside an already-entered Nix shell:

| State | Wall time | Result |
| --- | ---: | --- |
| Empty `build/dev` | 5:03.25 | Full native build and bundle; 1.09 GiB peak RSS, 9.13 cores average. Shared download and Go module caches were retained. |
| Fully built, original fingerprint cache | 2.67 s | Historical result; no component build system invoked. |
| Fully built, original fingerprints deleted | 1:04.26 | Historical result exposing repeated kernel/crun setup. |
| Fully built, native graphs repaired and fingerprints removed | 3.06 s | Every native graph checked; initramfs remained unchanged. |

In the recovery case, Cargo reported 0.08 seconds for Cloud Hypervisor and
0.03 seconds for virtiofsd. Kernel configuration/relinking, crun configuration,
initramfs assembly and the final Go link account for most of the remaining
time.

The recovery measurement exposed that the first implementation was only a
component-level cache: losing auxiliary state re-entered recipes that
regenerated the kernel configuration and reran crun's Autotools setup.
Component recipes were separated into Make fragments before removing that
cache.
The kernel `.config` is now a generated target of its actual config fragments,
so an unchanged existing configuration skips `tinyconfig`, fragment merging and
`olddefconfig`; Kbuild is entered directly and the unused development `bzImage`
is no longer requested. crun's ignored
Autotools products now live directly in its vendored checkout, while its
generated Makefile and objects remain in `build/dev/crun/build`; `autoreconf`
and configure each have explicit inputs and are skipped when those inputs are
unchanged. The copied source mirror and its destructive rsync were removed.

Useful independent targets are `dev-agent`, `dev-kernel`, `dev-vmm`,
`dev-virtiofsd`, `dev-crun`, `dev-u-root`, `dev-initramfs`, and `dev-bundle`.
They enter persistent native build graphs instead of invoking six warm
`nix build` processes merely to confirm existing links.

## Decision and sequence

1. The native build milestone is complete: `nix develop` exposes the required
   toolchains, upstream builds retain ordinary persistent output directories,
   and `make dev` atomically links the fully bundled executable while native
   build systems reuse unchanged objects.
2. Keep the existing Nix embedded build as the clean release and CI
   reproducibility check. Run it less often than the edit/test loop.
3. Use Make with proper dependencies initially. Consider Mage only if writing
   the orchestration in Go materially improves maintainability.
4. If shared remote caching becomes a measured requirement, run a bounded
   Buck2 spike: build `cmd/vmjail`, then implement one retained-output Linux
   action. Compare clean build, one-file rebuild, cache size and stale-output
   correctness. Compare Bazel if release stability and its larger ecosystem
   outweigh Buck2's incremental-action advantage.

For current single-machine development, Bazel or Buck2 would add a second
build graph before addressing the simpler problem: Nix is being used in the
hot loop where the native incremental tools should be used. A full migration
is therefore not recommended yet.
