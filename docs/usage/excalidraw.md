# Build and serve Excalidraw

Excalidraw is an external compatibility workload. It is not a vmjail source,
build input or release dependency. The optional `nix develop .#pnpm` shell
provides Node.js, Git, CA certificates and a Corepack-backed `pnpm`. Corepack
uses the version in the workload's `packageManager` field; for the tested
Excalidraw revision that was pnpm 11.28.12.

The examples assume `vmjail` names the bundled development or release
executable and `checkout` is an absolute path to an Excalidraw checkout.

## Build in one VM

Enter the optional workload shell and create a host directory for package
caches. The cache needs a direct mount: the guest `/tmp` is intentionally too
small for Excalidraw's dependency store.

```sh
nix develop .#pnpm

checkout=/absolute/path/to/excalidraw
cache=/absolute/path/to/excalidraw-pnpm-cache
mkdir -p "$cache"

vmjail -Mo \
  -R /nix/store \
  -R "$VMJAIL_PNPM_SHELL:/bin/sh" \
  -R "$VMJAIL_PNPM_ENV:/usr/bin/env" \
  -B "$checkout:$checkout" \
  -B "$cache:/work-cache" \
  --cwd "$checkout" \
  --use_pasta \
  --memory 4G \
  --max_cpus 4 \
  -E "PATH=$PATH" \
  -E HOME=/work-cache/home \
  -E XDG_CACHE_HOME=/work-cache/cache \
  -E COREPACK_HOME=/work-cache/corepack \
  -E "SSL_CERT_FILE=$SSL_CERT_FILE" \
  -E "NIX_SSL_CERT_FILE=$NIX_SSL_CERT_FILE" \
  -- /bin/sh -c 'pnpm install --frozen-lockfile && pnpm build'
```

The checkout mount retains `node_modules` and `excalidraw-app/build` after the
build VM exits. `/nix/store` is exposed read-only; no Nix dependency is copied
into the VM image. `--use_pasta` is needed for package downloads.

## Serve from another VM

The runtime mounts the completed checkout read-only. The HTTP server listens on
guest loopback. vmjail owns the host listener and forwards each connection over
vsock to guest `127.0.0.1:5001`, so the runtime does not need
`--use_pasta` or a guest-facing network interface.

```sh
tailscale_ip="$(tailscale ip -4)"

vmjail -Mo \
  -R /nix/store \
  -R "$VMJAIL_PNPM_SHELL:/bin/sh" \
  -R "$VMJAIL_PNPM_ENV:/usr/bin/env" \
  -R "$checkout:$checkout" \
  --cwd "$checkout" \
  --memory 1G \
  --max_cpus 2 \
  --bindhost "$tailscale_ip" \
  --publish 5000:5001 \
  -E "PATH=$PATH" \
  -- "$checkout/node_modules/.bin/http-server" \
    "$checkout/excalidraw-app/build" -a 127.0.0.1 -p 5001
```

Open `http://TAILSCALE_IP:5000/` from another permitted tailnet device. The
listener has no vmjail authentication layer; access is governed by the host's
Tailscale policy and firewall. Use `--bindhost 127.0.0.1` while testing locally.

This serves Excalidraw's static client. It does not add Excalidraw's separate
collaboration backend or make upstream self-hosted collaboration available.

## Validation and findings

The workflow was tested with two real KVM guests. The first installed 1,207
packages and produced `excalidraw-app/build`; the second mounted the checkout
read-only, served the result on guest loopback and returned the Excalidraw HTML
through a host-loopback published port.

The initial build placed pnpm's content-addressable store on guest `/tmp` and
exhausted that tmpfs. Moving `HOME`, `XDG_CACHE_HOME` and `COREPACK_HOME` onto a
dedicated writable mount fixed it. pnpm-generated executable shims also require
`/bin/sh`, and many Node scripts use `/usr/bin/env`; the optional shell exports
the exact Nix paths mounted above.
