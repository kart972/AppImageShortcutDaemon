#!/bin/bash
# AppImage Auto-Shortcut Daemon Installer
# This script installs the AppImage Auto-Shortcut Daemon to run at startup

# Check if inotify-tools is installed
if ! command -v inotifywait &> /dev/null; then
    echo "Error: inotify-tools is not installed."
    echo "Please install it using:"
    echo "  Ubuntu/Debian: sudo apt install inotify-tools"
    echo "  Fedora: sudo dnf install inotify-tools"
    echo "  Arch: sudo pacman -S inotify-tools"
    exit 1
fi

# 
USER_SCRIPS_FOLDER="$HOME/.local/bin"
USER_SEVICE_FOLDER="$HOME/.config/systemd/user/"


echo "Installing AppImage Auto-Shortcut Daemon..."
echo "Copying daemon script to ~/.local/bin..."
if [[ ! -d "$USER_SCRIPS_FOLDER" ]]; then
    mkdir -p $USER_SCRIPS_FOLDER
    echo " script folder created"
fi
cp -f "./appimage-daemon.sh" "$USER_SCRIPS_FOLDER/appimage-daemon"
chmod 755 $USER_SCRIPS_FOLDER/appimage-daemon

echo "Setting up systemd user service..."
if [[ ! -d "$USER_SEVICE_FOLDER" ]]; then
    mkdir -p $USER_SEVICE_FOLDER
    echo " service folder created"
fi

cp -f appimage-deamon.service ~/.config/systemd/user/appimage-daemon.service
systemctl --user daemon-reload
systemctl --user enable --now appimage-daemon.service

