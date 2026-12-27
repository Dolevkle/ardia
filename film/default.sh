set -euo pipefail
scripts/linux/apt-install.sh desktop-file-utils xdg-utils shared-mime-info mupdf libglib2.0-bin > /dev/null 2>&1
export HOME=$RUNNER_TEMP/h XDG_CURRENT_DESKTOP=GNOME; mkdir -p "$HOME/.config"
apps=/usr/share/applications
put() { python3 -c "import sys; sys.path.insert(0, 'scripts/linux'); import linux_formats; print(linux_formats.MAIN_DESKTOP_ENTRY.replace('Exec=ardia', 'Exec=/usr/bin/true'), end='')" | sudo tee $apps/ardia.desktop >/dev/null; sudo update-desktop-database -q $apps; }
show() { echo "ROW $1: $(gio mime application/pdf | head -1)"; }
drop() { sudo rm -f $apps/ardia.desktop; sudo update-desktop-database -q $apps; }
show "nothing set, before Ardia"; put; show "nothing set, with Ardia"; drop
printf '[Default Applications]\napplication/pdf=mupdf.desktop\n' | sudo tee $apps/gnome-mimeapps.list >/dev/null
show "the desktop's own default, before Ardia"; put; show "the desktop's own default, with Ardia"; drop; sudo rm $apps/gnome-mimeapps.list
gio mime application/pdf mupdf.desktop >/dev/null; show "the user's choice, before Ardia"; put; show "the user's choice, with Ardia"
