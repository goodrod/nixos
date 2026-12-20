{
  config,
  pkgs,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf mkOption types;
  settings = config.module.gaming.battlenet;

  battlenet = pkgs.writeShellApplication {
    name = "battlenet";
    runtimeInputs = with pkgs; [
      umu-launcher
      curl
      util-linux
      gnugrep
      procps
      findutils
    ];
    # notify-send is deliberately not a runtimeInput: the session PATH has a
    # wrapper (home-flake) that a store path here would shadow.
    text = ''
      prefix="''${BATTLENET_PREFIX:-$HOME/${settings.prefix}}"
      prefix="''${prefix%/}"
      export WINEPREFIX="$prefix"

      notify() {
        echo "$1: $2" >&2
        if command -v notify-send >/dev/null; then notify-send "$1" "$2" || true; fi
      }

      lock="$prefix/.battlenet.lock"

      # Every process of this prefix's Wine session (proton, wineserver, all
      # .exe) carries STEAM_COMPAT_DATA_PATH=<prefix>, set by umu. The
      # launcher shell and anything else holding the lock count too, so a
      # leftover can't keep the next launch from starting.
      session_pids() {
        local env pid
        for env in /proc/[0-9]*/environ; do
          pid="''${env#/proc/}"
          pid="''${pid%/environ}"
          [ "$pid" = "$$" ] && continue
          if grep -qzxF -e "STEAM_COMPAT_DATA_PATH=$prefix" -e "STEAM_COMPAT_DATA_PATH=$prefix/" "$env" 2>/dev/null \
            || [ -n "$(find "/proc/$pid/fd" -maxdepth 1 -lname "$lock" -print -quit 2>/dev/null)" ]; then
            echo "$pid"
          fi
        done
      }

      if [ "''${1:-}" = "--kill" ]; then
        # WoW shares the wineserver. Killing it mid-session loses the
        # SavedVariables/WTF writes it does on logout.
        if pgrep -x Wow.exe >/dev/null; then
          notify "Battle.net not killed" "WoW is still running. Exit WoW first."
          exit 1
        fi
        mapfile -t pids < <(session_pids)
        if [ "''${#pids[@]}" -eq 0 ]; then
          notify "Battle.net" "Not running."
          exit 0
        fi
        kill -9 "''${pids[@]}" 2>/dev/null || true
        for _ in $(seq 20); do
          [ -z "$(session_pids)" ] && break
          sleep 0.25
        done
        if [ -n "$(session_pids)" ]; then
          notify "Battle.net" "Some processes survived the kill."
          exit 1
        fi
        notify "Battle.net" "Killed."
        exit 0
      fi

      # One instance per prefix. Each umu-run gets its own container and
      # wineserver, so a second launch can't hand off to the first: both run
      # on the same prefix and the window goes black and ignores Close.
      mkdir -p "$prefix"
      exec 9>"$lock"
      if ! flock -n 9; then
        notify "Battle.net" "Already running, focusing it. Stuck? Middle-click its tray icon or run battlenet --kill."
        if command -v hyprctl >/dev/null; then
          hyprctl dispatch focuswindow class:steam_app_battlenet >/dev/null || true
        fi
        exit 0
      fi
      export GAMEID=umu-battlenet
      export STORE=battlenet
      export PROTONPATH=${pkgs.proton-ge-bin.steamcompattool}

      # Temporary: Valve's latest-public-beta SHA256SUMS (umu's only source) no
      # longer match the runtime images, so umu cannot install one. Steam has a
      # verified copy. Drop this once umu downloads work again.
      steam_runtime="$HOME/.local/share/Steam/steamapps/common/SteamLinuxRuntime_4"
      umu_runtime="''${XDG_DATA_HOME:-$HOME/.local/share}/umu/steamrt4"
      if [ ! -f "$umu_runtime/toolmanifest.vdf" ] && [ -f "$steam_runtime/toolmanifest.vdf" ]; then
        rm -rf "$umu_runtime"
        mkdir -p "$(dirname "$umu_runtime")"
        cp -a "$steam_runtime" "$umu_runtime"
        touch "$umu_runtime/.copied-from-steam"
      fi
      if [ -f "$umu_runtime/.copied-from-steam" ]; then
        export UMU_RUNTIME_UPDATE=0
      fi

      # Hyprland has no XEmbed tray, so Wine draws tray icons as stray
      # windows in the top-left corner instead.
      if [ ! -f "$prefix/.tray-icons-hidden" ]; then
        mkdir -p "$prefix"
        if umu-run reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' /v NoTrayItemsDisplay /t REG_DWORD /d 1 /f \
          && umu-run reg add 'HKCU\Software\Wine\Explorer' /v ShowSystray /t REG_DWORD /d 0 /f; then
          touch "$prefix/.tray-icons-hidden"
        fi
      fi

      launcher="$prefix/drive_c/Program Files (x86)/Battle.net/Battle.net Launcher.exe"
      if [ ! -f "$launcher" ]; then
        mkdir -p "$prefix"
        setup="$prefix/Battle.net-Setup.exe"
        curl -fL -o "$setup" "https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe"
        umu-run "$setup"
      fi
      # No exec: this shell holds the lock until umu-run returns
      # (proton waitforexitandrun waits for the whole session).
      umu-run "$launcher"
    '';
  };

  desktopItem = pkgs.makeDesktopItem {
    name = "battlenet";
    desktopName = "Battle.net";
    exec = "battlenet";
    icon = pkgs.fetchurl {
      url = "https://lutris.net/games/icon/battlenet.png";
      sha256 = "1an98sd6kibwlgdgai1ib8afh0n0cfczyqx0ksz1y9srvxmpvp1s";
    };
    categories = [ "Game" ];
  };
in
{
  options.module.gaming.battlenet = {
    enable = mkEnableOption "Battle.net under umu-launcher and Proton-GE, installed into its own prefix on first run";

    prefix = mkOption {
      type = types.str;
      default = "Games/battlenet";
      description = "Wine prefix, relative to the home directory. BATTLENET_PREFIX overrides it at runtime.";
    };
  };

  config = mkIf settings.enable {
    environment.systemPackages = [
      battlenet
      desktopItem
    ];
  };
}
