"""Settings passed to dmgbuild by release.sh."""
from pathlib import Path

app = Path(defines["app"])
files = [str(app)]
symlinks = {"Applications": "/Applications"}
format = "UDZO"
filesystem = "HFS+"
icon = str(app / "Contents/Resources/Voice.icns")
background = defines["image"]
window_rect = ((220, 165), (640, 382))
default_view = "icon-view"
icon_locations = {app.name: (158, 162), "Applications": (482, 162)}
icon_size = 98
text_size = 14
show_status_bar = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
