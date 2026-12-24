{ lib, pkgs, ... }:
{
  module.hyprland = {
    enable = true;
    autostart-from-tty = true;
    screenshot-editor-workspace = 50;
    monitors.middle = {
      name = "DP-1";
      workspace = 20;
      focusKey = "comma";
    };
    monitors.right = {
      name = "HDMI-A-1";
      settings = "preferred,2560x0,1.0";
      workspace = 30;
      focusKey = "period";
    };
    features = {
      categoryWorkspaces.enable = true;
      workspaceGrid.enable = true;
      columnTools.enable = true;
    };
    keys = {
      screenshot = "P";
      screenshotMonitor = "SHIFT + P";
      screenshotMenu = "CTRL + P";
      promote = null;
      record = "R";
      exit = "SHIFT + Delete";
    };
    startup-commands = [
      "steam -silent"
      "discord"
    ];
    luaConfig = lib.mkAfter ''
      -- Hovering another monitor must not move focus there.
      hl.config({ input = { follow_mouse = 0 }, misc = { mouse_move_focuses_monitor = false } })

      hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("nautilus --new-window"), { description = "File manager" })

      local function isSteamGame(pid)
        if pid == nil or pid <= 0 then return false end
        local f = io.open("/proc/" .. pid .. "/environ", "rb")
        if not f then return false end
        local env = f:read("a")
        f:close()
        local id = env:match("SteamGameId=([^\0]*)") or env:match("SteamAppId=([^\0]*)")
        return id ~= nil and id ~= "" and id ~= "0"
      end

      local function xy(v)
        if type(v) ~= "table" then return 0, 0 end
        return v.x or v[1] or 0, v.y or v[2] or 0
      end

      -- Battle.net's tray menu is a small floating window titled
      -- "Battle.net" that refuses keyboard focus, and Wine never sees
      -- clicks on Wayland windows, so it neither closes on Escape nor on
      -- an outside click. Track it and close it (WM_DELETE_WINDOW, which it
      -- supports, so Battle.net itself is not killed) when focus moves on.
      local bnetMenu = nil

      hl.on("window.active", function(w)
        if bnetMenu == nil then return end
        if w ~= nil and w.address == bnetMenu then return end
        local menu = bnetMenu
        bnetMenu = nil
        hl.dispatch(hl.dsp.window.close({ window = "address:" .. menu }))
      end)

      hl.on("window.close", function(w)
        if w ~= nil and w.address == bnetMenu then bnetMenu = nil end
      end)

      hl.on("window.open", function(w)
        if w == nil or w.class == nil or w.class == "steam" then return end
        -- The launchers rule matches the title and sent Battle.net popups
        -- to workspace 30, out of sight. Floating Battle.net windows open
        -- on the workspace shown on the monitor under the cursor (where the
        -- tray was clicked; with follow_mouse off, the focused monitor can
        -- be another one), below the bar.
        if w.class == "steam_app_battlenet" and w.floating then
          local mon = hl.get_monitor_at_cursor()
          local ws = mon and hl.get_active_workspace(mon) or hl.get_active_workspace()
          local target = "address:" .. w.address
          if ws ~= nil and (w.workspace == nil or w.workspace.id ~= ws.id) then
            hl.dispatch(hl.dsp.window.move({ window = target, workspace = ws.id }))
          end
          if mon ~= nil then
            local mx, my = xy(mon.position)
            local top = (type(mon.reserved) == "table" and mon.reserved.top) or 0
            local x, y = xy(w.at)
            local minY = my + top + 4
            if y < minY then
              hl.dispatch(hl.dsp.window.move({ window = target, x = math.max(x, mx), y = minY }))
            end
          end
          local width = xy(w.size)
          if width < 400 then bnetMenu = w.address end
          hl.dispatch(hl.dsp.focus({ window = target }))
          return
        end
        if w.title and w.title:match("^Battle%.net") then return end
        if not (w.class:match("^steam_app_") or w.class == "gamescope" or isSteamGame(w.pid)) then return end
        local target = "address:" .. w.address
        if w.workspace == nil or w.workspace.id ~= 10 then
          hl.dispatch(hl.dsp.window.move({ window = target, workspace = 10 }))
        end
        hl.dispatch(hl.dsp.focus({ window = target }))
        if w.fullscreen == 0 then
          hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen" }))
        end
      end)
    '';
  };
  module.workspaces.entries = {
    games = {
      id = 10;
      icon = "󰊴";
      persistent = true;
      match.class = "steam_app_.*|gamescope";
    };
    music = {
      id = 20;
      icon = "󰎆";
      persistent = true;
      match.title = ".*Spotify.*";
    };
    launchers = {
      id = 30;
      icon = "󰊗";
      persistent = true;
      match = {
        class = "steam|CurseForge|curseforge|heroic|net.lutris.Lutris|lutris|org.prismlauncher.PrismLauncher|com.usebottles.bottles|itch";
        title = "Battle\\.net.*";
      };
    };
    tools = {
      id = 50;
      icon = "󱁤";
    };
    mail = {
      id = 40;
      icon = "󰇮";
      persistent = true;
      match.class = "chrome-mail.google.com.*|chrome-calendar.google.com.*";
    };
    chat = {
      id = 60;
      icon = "󰭹";
      persistent = true;
      match = {
        class = "discord|vesktop";
        initialTitle = "discord|vesktop";
      };
    };
    term = {
      id = 80;
      icon = "󰆍";
      match.class = "Alacritty";
    };
    browser = {
      id = 90;
      icon = "󰈹";
      persistent = true;
      match.class = "firefox_firefox|firefox|Chromium";
    };
  };
  module.quickshell.enable = true;
  module.timer.enable = true;
  module.swaync.enable = false;
  module.dunst.enable = false;
  module.hyprpaper.enable = true;
  module.wlogout.enable = true;
  module.spotify.enable = true;
  module.discord.enable = true;
  module.steam-games-menu.enable = true;
  module.alacritty.enable = true;
  module.bash.enable = true;
  module.navi.enable = true;
  module.fuzzel = {
    enable = true;
    hidden = [
      "nixos-manual"
      "nm-connection-editor"
      "htop"
      "qt6ct"
      "nvidia-settings"
    ];
  };
  module.bluetooth.enable = true;
  module.icon-fonts.enable = true;

  home.packages = with pkgs; [
    nautilus
    claude-code
    nodejs # needed by claude-code plugin hooks
  ];

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "goodrod";
        email = "david.lindskog.hedstrom@pm.me";
      };
      init.defaultBranch = "main";
      core.pager = "less -r";
    };
  };

  programs.home-manager.enable = true;
}
