#!/bin/bash
# Installed as ~/.local/bin/container, ahead of Homebrew's on PATH. Apple's `container` registers
# and looks up its launchd services in the domain of the session it runs in: gui/<uid> from the GUI
# (Aqua), user/<uid> from ssh (Background). The services run in the GUI domain, where Cua Spaces'
# daemon can see them (DECISIONS Q343), so a call from any other session runs the real binary
# inside the GUI session. -E keeps the caller's environment: `container run -e VAR` copies values
# from it. With no one logged in at the GUI, asuser fails, and so does the call.
REAL=/opt/homebrew/bin/container
[ "$(launchctl managername 2>/dev/null)" = Aqua ] && exec "$REAL" "$@"
exec sudo -n -E launchctl asuser "$(id -u)" sudo -n -E -u "$(id -un)" "$REAL" "$@"
