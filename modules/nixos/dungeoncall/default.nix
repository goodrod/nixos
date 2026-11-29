{
  config,
  pkgs,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf mkOption types;
  settings = config.module.dungeoncall;
  user = config.module.home-manager.username;
  home = config.users.users.${user}.home;

  watch = pkgs.writeShellApplication {
    name = "dungeoncall-watch";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];
    text = builtins.readFile ./watch.sh;
  };
in
{
  options.module.dungeoncall = {
    enable = mkEnableOption ''
      forwarding of dungeon group requests from the WoW addon DungeonCall
      (read from WoW's chat log) to a Discord webhook'';
    channel = mkOption {
      type = types.str;
      default = "DungeonCallW1337";
      description = "In-game channel the addon posts to; must match DungeonCallDB.channel.";
    };
    chatLog = mkOption {
      type = types.str;
      default = "${home}/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Logs/WoWChatLog.txt";
      description = "WoW chat log the addon turns on.";
    };
    webhookFile = mkOption {
      type = types.str;
      default = "${home}/.config/dungeoncall/webhook";
      description = "File holding the Discord webhook URL. Kept outside the repo: the URL is a secret.";
    };
  };

  config = mkIf settings.enable {
    systemd.services.dungeoncall = {
      description = "Forward WoW DungeonCall requests to Discord";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      environment = {
        LOG = settings.chatLog;
        WEBHOOK_FILE = settings.webhookFile;
        CHANNEL = settings.channel;
      };
      serviceConfig = {
        User = user;
        ExecStart = "${watch}/bin/dungeoncall-watch";
        Restart = "always";
        RestartSec = 10;
      };
    };
  };
}
