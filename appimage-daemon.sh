#!/bin/bash

# AppImage Auto-Shortcut Daemon
# This script monitors a directory for AppImage files and automatically creates desktop shortcuts

# Configuration
APPIMAGE_DIR="$HOME/Applications/AppImages"
DESKTOP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/appimages"
LOG_FILE="$HOME/.appimage-daemon.log"

# Create necessary directories
mkdir -p "$APPIMAGE_DIR"
mkdir -p "$DESKTOP_DIR"
mkdir -p "$ICON_DIR"

# Function to log messages
log_message() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

# Function to extract icon from AppImage
extract_icon() {
    local appimage="$1"
    local app_name="$2"
    local icon_path="$ICON_DIR/${app_name}.png"
    
    # Try to extract icon using --appimage-extract
    cd "$(dirname "$appimage")" || return 1
    
    # Make AppImage executable if not already
    chmod +x "$appimage"
    
    # Extract the AppImage contents temporarily
    "$appimage" --appimage-extract >/dev/null 2>&1 || return 1
    
    # Look for icon files
    local icon_file=$(find squashfs-root -type f \( -name "*.png" -o -name "*.svg" \) | grep -iE "(icon|logo)" | head -n 1)
    
    if [ -z "$icon_file" ]; then
        # If no icon with "icon" or "logo" in name, get any png/svg
        icon_file=$(find squashfs-root -type f \( -name "*.png" -o -name "*.svg" \) | head -n 1)
    fi
    
    if [ -n "$icon_file" ]; then
        cp "$icon_file" "$icon_path"
        rm -rf squashfs-root
        echo "$icon_path"
        return 0
    else
        rm -rf squashfs-root
        return 1
    fi
}

# Function to create desktop entry
create_desktop_entry() {
    local appimage_path="$1"
    local appimage_filename=$(basename "$appimage_path" .AppImage)
    local appimage_name=$(clean_app_name "$appimage_filename")
    local desktop_file="$DESKTOP_DIR/${appimage_filename}.desktop"
    
    log_message "Creating desktop entry for: $appimage_name"
    
    # Make AppImage executable
    chmod +x "$appimage_path"
    
    # Try to extract icon
    local icon_path=$(extract_icon "$appimage_path" "$appimage_filename")
    
    if [ -z "$icon_path" ]; then
        icon_path="application-x-executable"
        log_message "Could not extract icon, using default"
    else
        log_message "Icon extracted to: $icon_path"
    fi
    
    # Create desktop entry
    cat > "$desktop_file" << EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=$appimage_name
Comment=AppImage application
Exec="$appimage_path" %U
Icon=$icon_path
Terminal=false
Categories=Utility;
EOF
    
    chmod +x "$desktop_file"
    log_message "Desktop entry created: $desktop_file"
    
    # Update desktop database
    update-desktop-database "$DESKTOP_DIR" 2>/dev/null
}

# Function to clean app name (remove version numbers and architecture info)
clean_app_name() {
    local raw_name="$1"
    
    # Remove common patterns: version numbers, architecture, etc.
    # Examples: -1.2.3, -v1.2.3, -x86_64, -amd64, -linux, etc.
    local cleaned=$(echo "$raw_name" | sed -E 's/-[0-9]+\.[0-9]+(\.[0-9]+)?(-[a-z0-9]+)?//g' | \
                                        sed -E 's/-(x86_64|amd64|i386|i686|arm64|armhf)//g' | \
                                        sed -E 's/-(linux|Linux)//g' | \
                                        sed -E 's/-v[0-9].*//g' | \
                                        sed -E 's/_/ /g' | \
                                        sed -E 's/-/ /g' | \
                                        sed -E 's/  +/ /g' | \
                                        xargs)
    
    echo "$cleaned"
}

# Function to process existing AppImages
process_existing_appimages() {
    log_message "Processing existing AppImages in $APPIMAGE_DIR"
    
    for appimage in "$APPIMAGE_DIR"/*.AppImage; do
        if [ -f "$appimage" ]; then
            local appimage_name=$(basename "$appimage" .AppImage)
            local desktop_file="$DESKTOP_DIR/${appimage_name}.desktop"
            
            # Only create if desktop entry doesn't exist
            if [ ! -f "$desktop_file" ]; then
                create_desktop_entry "$appimage"
            fi
        fi
    done
}


# Function to remove desktop entry
remove_desktop_entry() {
    local appimage_name=$(basename "$1" .AppImage)
    local desktop_file="$DESKTOP_DIR/${appimage_name}.desktop"
    local icon_file="$ICON_DIR/${appimage_name}.png"
    
    if [ -f "$desktop_file" ]; then
        rm "$desktop_file"
        log_message "Removed desktop entry: $desktop_file"
    fi
    
    if [ -f "$icon_file" ]; then
        rm "$icon_file"
        log_message "Removed icon: $icon_file"
    fi
    
    update-desktop-database "$DESKTOP_DIR" 2>/dev/null
}



# Main monitoring function
monitor_directory() {
    log_message "AppImage daemon started. Monitoring: $APPIMAGE_DIR"
    
    # Process existing AppImages first
    process_existing_appimages
    
    # Monitor directory for changes using inotifywait (only watch for new files)
    inotifywait -m -e create -e moved_to --format '%e %f' "$APPIMAGE_DIR" | while read event file; do
        if [[ "$file" == *.AppImage ]]; then
         case "$event" in
                CREATE|MOVED_TO)
                    sleep 1  # Wait a moment for file to be fully copied
                    create_desktop_entry "$APPIMAGE_DIR/$file"
                    ;;
                DELETE|MOVED_FROM)
                    remove_desktop_entry "$file"
                    ;;
            esac
        fi
    done
}

# Check if inotify-tools is installed
if ! command -v inotifywait &> /dev/null; then
    echo "Error: inotify-tools is not installed."
    echo "Please install it using:"
    echo "  Ubuntu/Debian: sudo apt install inotify-tools"
    echo "  Fedora: sudo dnf install inotify-tools"
    echo "  Arch: sudo pacman -S inotify-tools"
    exit 1
fi

# Start monitoring
monitor_directory
