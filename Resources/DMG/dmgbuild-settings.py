import os.path

app = defines["app"]

files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {os.path.basename(app): (160, 190), "Applications": (480, 190)}
background = defines["background"]
icon = "Resources/AppIcon.icns"

window_rect = ((200, 120), (640, 400))
default_view = "icon-view"
icon_size = 128
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

format = "ULFO"
filesystem = "HFS+"
