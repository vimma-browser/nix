# For configurations without flakes: builds Vimma against the nixpkgs they pass, or <nixpkgs>.
{ pkgs ? import <nixpkgs> { } }: pkgs.callPackage ./package.nix { }
