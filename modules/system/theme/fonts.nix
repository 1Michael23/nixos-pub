{
  pkgs,
  ...
}:

{
  fonts.packages = with pkgs; [
    inter
    source-code-pro
  ];

  fonts.fontconfig.defaultFonts = {
    monospace = [ "Source Code Pro" ];
    sansSerif = [ "Inter" ];
    serif = [ "DejaVu Serif" ];
    emoji = [ "Noto Color Emoji" ];
  };
}
