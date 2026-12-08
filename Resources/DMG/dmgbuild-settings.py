# dmgbuild settings for Sorl.dmg. .config/mise/tasks/dmg passes `app` and `background` with -D; dmgbuild provides
# `defines`. Icon positions are icon centres in the 640 x 400 window; the background's arrow runs between them.
import os.path

app = defines["app"]

files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {os.path.basename(app): (160, 190), "Applications": (480, 190)}
background = defines["background"]
icon = "Resources/AppIcon.icns"  # the volume's own icon, on the desktop and in Finder's sidebar

window_rect = ((200, 120), (640, 400))
default_view = "icon-view"
icon_size = 128
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

format = "ULFO"  # LZFSE: smaller than UDZO; needs macOS 10.11+, and Sorl needs 15
filesystem = "HFS+"
