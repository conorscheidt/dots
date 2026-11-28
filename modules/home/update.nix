{
  config,
  lib,
  pkgs,
  ...
}:
let
  flake = "${config.home.homeDirectory}/dev/dots";
  state = "${config.xdg.stateHome}/flake-update";
  subject = "flake: update inputs";

  update = pkgs.writeShellApplication {
    name = "flake-update";
    runtimeInputs = [ config.programs.git.package ];
    text = ''
      notify() {
        /usr/bin/osascript -e "display notification \"$1\" with title \"dots\""
      }

      # Neovim nightly compiles from source, so only on mains power.
      /usr/bin/pmset -g batt | grep -q "AC Power" || exit 0

      cd ${lib.escapeShellArg flake}
      # Only from a lock that matches the last commit on main; anything else
      # is work in progress.
      [ "$(git branch --show-current)" = main ] || exit 0
      git diff --quiet HEAD -- flake.lock || exit 0

      echo "== $(date '+%F %T')"
      nix flake update
      git diff --quiet -- flake.lock && exit 0

      mkdir -p ${lib.escapeShellArg state}
      # The link keeps the build from being collected before it is activated.
      if nix build --out-link ${lib.escapeShellArg "${state}/result"} 2>&1 | tee ${lib.escapeShellArg "${state}/build.log"}; then
        # Updates nobody has pushed yet stay one commit.
        if [ "$(git log -1 --format=%s)" = ${lib.escapeShellArg subject} ] &&
          ! git merge-base --is-ancestor HEAD origin/main 2>/dev/null &&
          git diff --quiet HEAD~1 HEAD -- . ':!flake.lock'; then
          git commit --quiet --amend --no-edit -- flake.lock
        else
          git commit --quiet --message ${lib.escapeShellArg subject} -- flake.lock
        fi
        changed=$(nix store diff-closures /run/current-system ${lib.escapeShellArg "${state}/result"} | tee /dev/stderr | grep -c '→' || true)
        # A pin that nixpkgs has overtaken says so while evaluating.
        pins=$(grep -c '^evaluation warning' ${lib.escapeShellArg "${state}/build.log"} || true)
        note="Update built: $changed packages changed. Run nds."
        [ "$pins" -eq 0 ] || note="$note $pins pinned versions can go."
        notify "$note"
      else
        git restore -- flake.lock
        notify "Update did not build; the lock is unchanged. See Library/Logs/flake-update.log"
      fi
    '';
  };
in
{
  # Updates the lock and builds the result every night. Only a lock that builds
  # is committed, and nothing is activated: that stays `nds`.
  launchd.agents.flake-update = {
    enable = true;
    config = {
      ProgramArguments = [ (lib.getExe update) ];
      # Determinate's nix, which matches the running daemon.
      EnvironmentVariables.PATH = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin";
      # A run missed while asleep happens on waking.
      StartCalendarInterval = [
        {
          Hour = 4;
          Minute = 30;
        }
      ];
      ProcessType = "Background";
      LowPriorityIO = true;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/flake-update.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/flake-update.log";
    };
  };
}
