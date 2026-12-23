# Installer window for `make dmg` (dmgbuild settings). background.png is 660x400, with a @2x version for Retina.
files = ["build/Ping.app"]
symlinks = {"Applications": "/Applications"}
icon = "macos/Resources/Ping.icns"
background = "macos/dmg/background.png"
format = "UDZO"
window_rect = ((200, 200), (660, 432))  # 32 for the title bar, or Finder adds scroll bars
icon_locations = {"Ping.app": (170, 189), "Applications": (490, 189)}
icon_size = 128
text_size = 13
