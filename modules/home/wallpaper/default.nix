# The wallpaper is tonight's Moon. One disc on an oxblood ground holds a
# Gustave Doré engraving for Paradise Lost (1866): where the Sun falls it
# prints in bone and ink, and past the terminator the whole plate stays,
# printed in earthshine. Seven plates follow the poem through the lunar month,
# about four days each; the Moon's surface is NASA's LRO albedo. All sources
# are in the public domain.
{
  lib,
  pkgs,
  ...
}:
let
  # layers/ holds each plate pre-printed at five line weights plus the Moon's
  # albedo and maria; compose.py lights them for each day of the month.
  wallpapers = pkgs.runCommand "wallpapers" {
    nativeBuildInputs = [
      (pkgs.python3.withPackages (p: [
        p.numpy
        p.pillow
      ]))
    ];
  } "python3 ${./compose.py} ${./layers} $out";
in
{
  # Runs at login, hourly, and whenever the images change. desktoppr prints one
  # path per display, so the picture is set only when a display shows another.
  launchd.agents.wallpaper = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.writeShellScript "set-wallpaper" ''
          desktoppr=${lib.getExe pkgs.desktoppr}
          set -- ${wallpapers}/*.png
          # Mean lunations since the mean new moon of 2000-01-06 14:20 UTC; within
          # a day of the true phase.
          shift $(( ($(/bin/date +%s) - 947168374) % 2551443 * $# / 2551443 ))
          if "$desktoppr" | /usr/bin/grep -qvxF "$1"; then
            exec "$desktoppr" "$1"
          fi
        ''}"
      ];
      RunAtLoad = true;
      StartInterval = 3600;
    };
  };
}
