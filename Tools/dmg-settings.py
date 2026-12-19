"""Finder window for the local test image. Run with Tools/package-test.sh."""
from pathlib import Path

app = Path("build/universal/LznPlayer.app").resolve()
files = [str(app)]
icon = str(app / "Contents/Resources/AppIcon.icns")
background = str(Path(defines["art"]) / "Install.png")
format = "ULFO"
symlinks = {"Applications": "/Applications"}
# Setting a per-item hidden extension writes FinderInfo to the signed app.
# Leave extension visibility to the user's Finder preferences.
window_rect = ((160, 140), (660, 414))
icon_locations = {"LznPlayer.app": (174, 188), "Applications": (486, 188)}
icon_size = 98
text_size = 13
grid_spacing = 150
default_view = "icon-view"
