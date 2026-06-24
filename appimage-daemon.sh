#!/bin/bash

# AppImage Auto-Shortcut Daemon
# This script monitors a directory for AppImage files and automatically creates desktop shortcuts

# Manually set path for service context
PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin

# Configuration
APPIMAGE_DIR="$HOME/Applications/AppImages"
DESKTOP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/appimages"
LOG_FILE="$HOME/.appimage-daemon.log"
USER_ICONS_DIR="$HOME/.local/share/icons/hicolor"

# Application Default icons path
APPLICATION_DEFAULT_ICON_PATH="usr/share/icons/hicolor"


# debuging
debugging=0

# args handling
for arg in "$@"; do
  case $arg in --debug|-d) debugging=1 ;;

  esac
done


# Create necessary directories
mkdir -p "$APPIMAGE_DIR"
mkdir -p "$DESKTOP_DIR"
mkdir -p "$ICON_DIR"

# Function to log messages
log_message() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
    if [ "$debugging" = 1 ]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1">&2
    fi
}

# Function to extract icon from AppImage
extract_icon() {
    local appimage="$1"
    local app_name="$2"
    local icon_path="$ICON_DIR/${app_name}.png"
    local find_icon=0
    
    # Try to extract icon using --appimage-extract
    cd "$(dirname "$appimage")" || return 1
    
    # Make AppImage executable if not already
    chmod +x "$appimage"
    
    # Extract the AppImage contents temporarily
    "$appimage" --appimage-extract >/dev/null 2>&1 || return 1

    # Different resolutions of icons support
    local icons_folders=$(ls squashfs-root/$APPLICATION_DEFAULT_ICON_PATH 2>/dev/null)
    # log_message "folders $icons_folders"
    for icons_folder in $icons_folders; do
        if [[ "$icons_folder" != *"x"* ]]; then
            continue
        fi
        local icon_file=$(find "squashfs-root/$APPLICATION_DEFAULT_ICON_PATH/$icons_folder" -type f \( -name "*.png" -o -name "*.svg" \) | grep -iE "(icon|logo)" | head -n 1)
        
        if [ -n "$icon_file" ]; then
            find_icon=1
            cp "$icon_file" "$USER_ICONS_DIR/$icons_folder/apps/$app_name.png"
            log_message "✓ Copied icon to: $USER_ICONS_DIR/$icons_folder/apps/${app_name}.png"
        fi
    done
    # Should return application name because it's default handling of icons by desktop environment
    if [ $find_icon -eq 1 ]; then
        # update gnome icon cache
        gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor >/dev/null
        rm -rf squashfs-root
        echo "$app_name"
        return 0
    fi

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
    log_message "Icon path returned from extract_icon: $icon_path"
    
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
                                        sed -E 's/-(x64|x86_64|amd64|i386|i686|arm64|armhf)//g' | \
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
    local appimage_path="$1"
    local appimage_filename=$(basename "$appimage_path" .AppImage)
    local desktop_file="$DESKTOP_DIR/${appimage_filename}.desktop"
    local icon_file="$ICON_DIR/${appimage_filename}.png"
    
    log_message "======== REMOVE FUNCTION CALLED ========"
    log_message "Input path: $appimage_path"
    log_message "Extracted filename: $appimage_filename"
    log_message "Looking for desktop file: $desktop_file"
    log_message "Looking for icon file: $icon_file"
    
    local removed_something=0
    
    if [ -f "$desktop_file" ]; then
        rm -f "$desktop_file"
        log_message "✓ Removed desktop file: $desktop_file"
        removed_something=1
    else
        log_message "✗ Desktop file not found at: $desktop_file"
    fi
    
    # Also remove different resolutions of icons is exists
    local icons_folders=$(ls $USER_ICONS_DIR 2>/dev/null)
    # log_message "Checking user icons folders: $icons_folders"
    for icons_folder in $icons_folders; do
        if [[ "$icons_folder" != *"x"* ]]; then
            continue
        fi
        local local_icon_file="$USER_ICONS_DIR/$icons_folder/apps/${appimage_filename}.png"
        
        if [ -f "$local_icon_file" ]; then
            rm -f "$local_icon_file"
            log_message "✓ Removed icon file: $local_icon_file"
            removed_something=1
        else
            log_message "✗ Icon file not found at: $local_icon_file"
        fi
    done

    if [ -f "$icon_file" ]; then
        rm -f "$icon_file"
        log_message "✓ Removed icon file: $icon_file"
        removed_something=1
    else
        log_message "✗ Icon file not found at: $icon_file"
    fi
    
    if [ $removed_something -eq 1 ]; then
        update-desktop-database "$DESKTOP_DIR" 2>/dev/null
        log_message "✓ Updated desktop database"
    fi
    
    log_message "======== REMOVE FUNCTION COMPLETED ========"
}

# Now support all cases file extension for appimage
# Correct any variations of .AppImage extension (e.g., .appimage, .APPIMAGE, .AppImage, etc.)
# By rewriting the file extension to .AppImage
correct_appimage_extension() {
    local filename="$1"
    local lower=$(echo "$filename" | tr '[:upper:]' '[:lower:]')
    
    if [[ "$lower" == *.appimage && "$filename" != *.AppImage ]]; then
        mv "$APPIMAGE_DIR/$filename" "$APPIMAGE_DIR/${filename%.*}.AppImage"
        filename="${filename%.*}.AppImage"
        log_message "Renamed file to have correct extension: $filename"
    else
        log_message "$filename"
    fi
}   


# Main monitoring function
monitor_directory() {
    log_message "AppImage daemon started. Monitoring: $APPIMAGE_DIR"
    
    # Process existing AppImages first
    process_existing_appimages
    
    # Monitor directory for changes using inotifywait
    # Use pipe character | as delimiter to handle filenames with spaces
    # Because of buffering issues with inotifywait on linux, as it waits for 4KB data to pass it through "|", we use stdbuf to ensure real-time output
    stdbuf -oL inotifywait -m -e create -e moved_to -e delete -e moved_from --format '%e|%f' "$APPIMAGE_DIR" | while IFS='|' read -r event file; do
        # Skip inotifywait setup messages
        if [[ "$event" == "Setting up watches."* ]] || [[ "$event" == "Watches established."* ]]; then
            continue
        fi
        log_message "Event detected: [$event] File: [$file]"
        
        correct_appimage_extension "$file"

        if [[ "$file" == *.AppImage ]]; then
            
            log_message "Processing .AppImage file: $file"
            case "$event" in
                CREATE|MOVED_TO)
                    log_message "Event matched: CREATE or MOVED_TO"
                    sleep 1  # Wait a moment for file to be fully copied
                    create_desktop_entry "$APPIMAGE_DIR/$file"
                    log_message "Finished processing new AppImage: $file"
                    ;;
                DELETE|MOVED_FROM)
                    log_message "Event matched: DELETE or MOVED_FROM"
                    remove_desktop_entry "$APPIMAGE_DIR/$file"
                    log_message "Finished processing removed AppImage: $file"
                    ;;
                *)
                    log_message "Unknown event: $event"
                    ;;
            esac
        else
            log_message "File does not match *.AppImage pattern: [$file]"
        fi
    done
}


# Start monitoring
monitor_directory
