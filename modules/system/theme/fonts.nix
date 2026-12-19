{
  pkgs,
  ...
}:

{
  fonts.packages = with pkgs; [
    source-code-pro
  ];

  fonts.fontconfig.defaultFonts = {
    monospace = [ "Source Code Pro" ];
    sansSerif = [ "DejaVu Sans" ];
    serif = [ "DejaVu Serif" ];
    emoji = [ "Noto Color Emoji" ];
  };
}
