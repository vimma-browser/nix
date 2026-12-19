# Vimma for Nix: the release tarball repackaged for the Nix store, x86_64-linux only.
# package.nix is the release's vimma.nix, which vimma-browser/vimma's nix.yml pushes here at each
# release; edit its generator there (tools/package/nix.ts), not the file here.
{
  description = "Vimma, the keyboard-first browser, for Nix";

  # The run-time libraries of every flake user who does not make this input follow their own
  # nixpkgs come from the revision flake.lock pins, which update-lock.yml moves each week.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
    in
    {
      packages.${system} = {
        vimma = nixpkgs.legacyPackages.${system}.callPackage ./package.nix { };
        default = self.packages.${system}.vimma;
      };

      # Adds pkgs.vimma, built against the nixpkgs the overlay is applied to.
      overlays.default = final: prev: { vimma = final.callPackage ./package.nix { }; };
    };
}
