# Mise en page de la fenêtre du DMG (lue par dmgbuild, voir package.sh).
format = "UDZO"
files = [("/Applications/Oval.app", "Oval.app"), "Lisez-moi.txt"]
symlinks = {"Applications": "/Applications"}
background = defines["fond"]
window_rect = ((200, 160), (660, 480))        # barre de titre comprise
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 96
text_size = 12
# Centres des icônes, à la place prévue par design/dmg.html.
icon_locations = {"Oval.app": (190, 292), "Applications": (470, 292), "Lisez-moi.txt": (560, 80)}
