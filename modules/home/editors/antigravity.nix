{ pkgs, ... }:

{
  programs.antigravity = {
    enable = true;
    package = pkgs.antigravity-ide;
  };
}
