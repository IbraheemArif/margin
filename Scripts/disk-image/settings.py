"""How the window of the disk image looks. Read by dmgbuild, see Scripts/make-disk-image.sh."""

from pathlib import Path

app = Path(defines["app"])  # noqa: F821
here = Path(defines["here"])  # noqa: F821

format = "ULFO"
filesystem = "APFS"
files = [str(app)]
symlinks = {"Applications": "/Applications"}
# Hiding the extension here would write into the app, and its signature would no longer hold.
icon = str(app / "Contents/Resources/AppIcon.icns")

# The picture is 640 by 420. The window is taller by its title bar.
background = str(here / "background.tiff")
window_rect = ((200, 160), (640, 448))
icon_locations = {app.name: (180, 238), "Applications": (460, 238)}
icon_size = 112
text_size = 13
show_icon_preview = False
