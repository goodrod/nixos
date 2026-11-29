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
      lua
      inotify-tools
      procps
      util-linux
    ];
    text = builtins.readFile ./watch.sh;
  };
in
{
  options.module.dungeoncall = {
    enable = mkEnableOption ''
      posting of dungeon group requests from the WoW addon DungeonCall (read
      from its SavedVariables) to a Discord webhook'';
    savedVariables = mkOption {
      type = types.str;
      default = "${home}/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/WTF/Account/WARTIX1337/SavedVariables/DungeonCall.lua";
      description = "The addon's SavedVariables file; WoW rewrites it on every UI reload.";
    };
    addonDir = mkOption {
      type = types.str;
      default = "${home}/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/DungeonCall";
      description = "The installed addon; its Board.lua (dungeon list, merge rule, board drawing) is shared with this service.";
    };
    boardMessageId = mkOption {
      type = types.str;
      default = "1576620229067411476";
      description = "The group's shared board message. Scripts edit it and never post their own board.";
    };
    webhookFile = mkOption {
      type = types.str;
      default = "${home}/.config/dungeoncall/webhook";
      description = "File holding the Discord webhook URL. Kept outside the repo: the URL is a secret.";
    };
  };

  config = mkIf settings.enable {
    systemd.services.dungeoncall = {
      description = "Post WoW DungeonCall requests to Discord";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      environment = {
        SAVED_VARIABLES = settings.savedVariables;
        WEBHOOK_FILE = settings.webhookFile;
        PACT = "${./pact.lua}";
        BOARD_LUA = "${settings.addonDir}/Board.lua";
        BOARD_MESSAGE_ID = settings.boardMessageId;
      };
      serviceConfig = {
        User = user;
        StateDirectory = "dungeoncall";
        ExecStart = "${watch}/bin/dungeoncall-watch";
        Restart = "always";
        RestartSec = 10;
      };
    };
  };
}
