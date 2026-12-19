# Vimma for Nix

[Vimma](https://github.com/vimma-browser/vimma), the keyboard-first browser, for NixOS and Nix:
Vim- and tmux-style keys on Firefox, which you can remap in `config.toml`. This flake installs
the signed release tarball, repackaged for the Nix store, with `vimma`, `vimma-ctl` and
`vimma-open` on `PATH`, the desktop entry, and one profile across updates. x86_64-linux only.

The package arrives with Vimma's next release: until then this repository has no `package.nix`,
and the commands below have nothing to install.

## Install

Into your profile:

```sh
nix profile add github:vimma-browser/nix#vimma
```

As a flake input of a NixOS or Home Manager configuration:

```nix
{
  inputs.vimma.url = "github:vimma-browser/nix";
  # Optional: build against your own nixpkgs instead of the revision this flake's lock pins.
  inputs.vimma.inputs.nixpkgs.follows = "nixpkgs";
}
```

then add `inputs.vimma.packages.x86_64-linux.vimma` to `environment.systemPackages` or
`home.packages`, or apply `inputs.vimma.overlays.default` and use `pkgs.vimma`.

Without flakes, import `default.nix` with your configuration's `pkgs`:

```nix
environment.systemPackages = [
  (import (fetchTarball "https://github.com/vimma-browser/nix/archive/main.tar.gz") { inherit pkgs; })
];
```

`fetchTarball` without a hash takes the newest revision once Nix's tarball cache expires. To pin
one, name a commit's archive and its hash:
`fetchTarball { url = "https://github.com/vimma-browser/nix/archive/<commit>.tar.gz"; sha256 = "<hash>"; }`.

## Update

Vimma tells you when a release is out. Update the flake input or channel that provides it and
rebuild, or upgrade the profile element:

```sh
nix profile upgrade vimma
```

Then quit Vimma and start it again: `:restart` starts the generation that is already running.

Going back to an older generation stops at Firefox's prompt that the profile was used by a newer
version, because opening it with an older one can lose data. To do it anyway, start Vimma with
`--allow-downgrade`, or give the older version a profile of its own.

## How this repository works

- `package.nix` is the release asset `vimma.nix`, which Vimma's release workflow (`nix.yml`)
  pushes here when a release is published, once it has checked the file against the release's
  signed `SHA256SUMS`. Change it in
  [vimma-browser/vimma](https://github.com/vimma-browser/vimma) (`tools/package/nix.ts`), not
  here.
- `flake.lock` pins the nixpkgs that supplies the run-time libraries to flake users who do not
  bring their own. `.github/workflows/update-lock.yml` moves it to the newest `nixos-unstable`
  each week, once the package builds and passes its smoke test on it.
- `.github/workflows/check.yml` builds the package through the flake and through `default.nix`
  against the locked nixpkgs, the current NixOS stable branch and `nixos-unstable`, and runs
  Vimma's smoke script (`tools/package/nix-smoke.sh`) from the commit the release was built from.
- Every other file changes by pull request.
