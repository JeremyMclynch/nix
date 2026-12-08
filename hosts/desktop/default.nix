{ inputs, lib, options, config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../roles/desktop.nix

    ../../modules/core/boot.nix
    ../../modules/core/networking.nix
    ../../modules/core/i18n.nix
    ../../modules/core/nix.nix
    ../../modules/core/users.nix

    ../../modules/desktop/gnome.nix
    ../../modules/desktop/noctalia-greeter.nix
    ../../modules/desktop/printing.nix
    ../../modules/desktop/hyprland.nix

    ../../modules/hardware/nvidia.nix

    ../../modules/services/audio-pipewire.nix
    ../../modules/services/tailscale.nix
    ../../modules/services/ssh-origin.nix
    ../../modules/services/keyd.nix

    ../../modules/caelestia/deps.nix

    ../../modules/power/bluetooth.nix
    ../../modules/noctalia/noctalia.nix

    ../../modules/dev/environment.nix
    ../../modules/dev/buildroot.nix
  ];

  programs.nix-ld.enable = true;
  fonts.fontDir.enable = true;

  networking.hostName = "nixos-desktop";

  virtualisation.docker = {
    enable = true;
    # Move Docker off its default 172.17.0.0/16 bridge. This LAN hands out
    # addresses in 172.16.0.0/12 (DHCP gave this host 172.17.0.5/20, gateway
    # 172.17.0.1), which collides head-on with docker0's default 172.17.0.1/16:
    # the kernel then treats 172.17.0.0/16 (incl. the real gateway .1) as local
    # to docker0 and stops answering the gateway's "who-has 172.17.0.5" ARP,
    # so the gateway can't learn our MAC and blackholes return traffic in
    # ~30s cycles. Relocate the default bridge (bip) and the pool Docker carves
    # user/compose networks from to 10.x, well clear of this network's 172.16/12.
    daemon.settings = {
      bip = "10.200.0.1/24";
      default-address-pools = [
        { base = "10.201.0.0/16"; size = 24; }
      ];
    };
  };

  qt.platformTheme = "qt5ct";

  services.openssh = {
    enable = true;
    settings.X11Forwarding = true;
  };

  services.upower.enable = true;

  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;
  systemd.targets.hibernate.enable = false;
  systemd.targets.hybrid-sleep.enable = false;

  services.xserver.enable = true;
  services.xserver.desktopManager.xfce.enable = true;
  services.xrdp.enable = true;
  services.xrdp.defaultWindowManager = "startxfce4";
  services.xrdp.openFirewall = true;

  # XFCE (enabled above for xrdp) ships xfce4-notifyd, a D-Bus-activated
  # notification daemon. In the local Hyprland/GNOME session it races Noctalia
  # for the org.freedesktop.Notifications bus name and sometimes wins, so
  # notifications show up as generic XFCE popups instead of Noctalia's. Mask the
  # unit so it can never be activated and Noctalia always owns notifications.
  # (The remote xrdp XFCE session then has no popup daemon, which is fine here.)
  systemd.user.services.xfce4-notifyd.enable = false;

  services.sysstat.enable = true;

  services.udev = {
    packages = with pkgs; [
      qmk
      qmk-udev-rules
      qmk_hid
      via
    ];
    extraRules = ''
    ACTION=="add", SUBSYSTEM=="sound", ATTRS{idVendor}=="0fd9", ATTRS{idProduct}=="008c", ENV{ELGATO_LOOPBACK}="1", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="capture-card-loopback.service"
    ACTION=="remove", SUBSYSTEM=="sound", ENV{ELGATO_LOOPBACK}=="1", RUN+="${pkgs.systemd}/bin/systemctl --user --machine=jeremy@ stop capture-card-loopback.service"
    '';
  };

  environment.variables = {
    GDK_SCALE = "1";
#    AQ_DRM_DEVICES = "/dev/dri/card2";
  };

  services.flatpak.enable = true;

  documentation.dev.enable = true;

  programs.steam = {
    enable = true;
    extest.enable = true;
    extraPackages = [ pkgs.hidapi ];
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];
  };

  hardware.steam-hardware.enable = true;

  programs.gamescope = {
    enable = true;
    capSysNice = false;
  };

#  services.displayManager.sessionPackages = [
#    (pkgs.runCommand "gamescope-session" {
#      passthru.providedSessions = [ "gamescope-session" ];
#    } ''
#      mkdir -p $out/share/wayland-sessions
#      cat > $out/share/wayland-sessions/gamescope-session.desktop <<EOF
#      [Desktop Entry]
#      Name=Gamescope (HDR Gaming)
#      Comment=Steam Big Picture on OLED via dGPU
#      Exec=env WLR_DRM_DEVICES=/dev/dri/card1 MESA_VK_DEVICE_SELECT=1002:744c gamescope --backend drm --prefer-output DP-1 -W 2560 -H 1440 -r 240 --hdr-enabled --adaptive-sync --steam --expose-wayland --force-grab-cursor -- steam -tenfoot -gamepadui -steamos3 -steampal
#      Type=Application
#      DesktopNames=gamescope
#      EOF
#    '')
#  ];

systemd.user.services.capture-card-loopback = {
  description = "Loopback Elgato capture card audio to FiiO K3";
  # Start with the user session, after PipeWire is up. The udev rule's
  # SYSTEMD_USER_WANTS only reliably triggers on a *hot-plug* while logged in;
  # for a card already attached at boot, its `add` event fires before the user
  # systemd instance exists, so nothing pulls the (static) unit in. Giving it an
  # install target makes it come up every login regardless. pw-loopback tolerates
  # the target nodes being absent (it links them when they appear), so it's
  # harmless when the card/DAC isn't plugged in; the udev rules still stop/start
  # it on unplug/replug.
  wantedBy = [ "default.target" ];
  wants = [ "pipewire.service" ];
  after = [ "pipewire.service" ];
  serviceConfig = {
    ExecStart = ''
      ${pkgs.pipewire}/bin/pw-loopback \
        --capture-props=node.target=alsa_input.usb-Elgato_Elgato_Game_Capture_Neo_ABAMB5131042KX-02.analog-stereo \
        --playback-props=node.target=alsa_output.usb-GuangZhou_FiiO_Electronics_Co._Ltd_FiiO_K3-00.analog-stereo
    '';
    Restart = "on-failure";
    RestartSec = 2;
  };
};

  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
    };
    keyboard.qmk.enable = true;
  };

  # boot.kernelParams = [
  #   "video=DP-1:2560x1440@240"
  #   "video=DP-2:2560x1440@180"
  # ];

  programs.neovim.enable = true;

  environment.systemPackages = with pkgs; [
    wget
    neovim
    chromium
    git
    #quartus-prime-lite
    debootstrap
    xhost
    docker
    podman
    darkly
    adwaita-icon-theme
    bluetui
    via
    winboat
    gamescope-wsi
    networkmanager-openconnect
    webkitgtk_4_1
    libnma-gtk4
    python314
    networkmanagerapplet
    debootstrap
    apptainer
    wofi
    lutris
    bottles
    wineWow64Packages.waylandFull
    # rpcs3  # upstream build broken: undefined reference to __glewXSwapIntervalEXT in GLGSRender
    #discord
    kicad
    # Pinned to anipy-cli's own nixpkgs via inputs.nixpkgs-anipy (see flake.nix)
    # because its bundled poetry2nix fork does not build against current unstable.
    inputs.anipy-cli.packages.${pkgs.system}.default
    mkosi
    rclone
    discord
    # SimulIDE ships its own icons drawn for a light background (it never uses
    # the icon theme), so run it without qt5ct's dark palette to keep them legible.
    (symlinkJoin {
      name = "simulide";
      paths = [ simulide ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/simulide --unset QT_QPA_PLATFORMTHEME
      '';
    })
    qucs-s
    stm32cubemx
  ];

  system.stateVersion = "25.11";
}
