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

echo "Installing AppImage Auto-Shortcut Daemon..."
echo "Copying daemon script to ~/.local/bin..."
cp -f ./appimage-daemon.sh ~/.local/bin/appimage-daemon
chmod 755 ~/.local/bin/appimage-daemon

echo "Setting up systemd user service..."
cp -f appimage-deamon.service ~/.config/systemd/user/appimage-daemon.service
systemctl --user daemon-reload
systemctl --user enable --now appimage-daemon.service

