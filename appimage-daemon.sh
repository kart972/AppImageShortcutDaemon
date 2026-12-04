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

# Function to get StartupWMClass from the AppImage's bundled .desktop file (without running the app)
extract_wm_class() {
    local bundled_desktop="$1"
    [ -r "$bundled_desktop" ] || return 1

    # 1. Read StartupWMClass= directly from the bundled .desktop file
    local wm_class=$(grep -m 1 '^StartupWMClass=' "$bundled_desktop" | cut -d'=' -f2- | tr -d '\r')

    # 2. Fallback: use the bundled .desktop filename (e.g. io.missioncenter.MissionCenter.desktop -> io.missioncenter.MissionCenter)
    if [ -z "$wm_class" ]; then
        wm_class=$(basename "$bundled_desktop" .desktop)
    fi

    echo "$wm_class"
}

# Function to extract icon from already-extracted squashfs-root
extract_icon() {
    local squashfs_root="$1"
    local app_name="$2"
    local icon_path="$ICON_DIR/${app_name}.png"
    local find_icon=0

    [ -d "$squashfs_root" ] || return 1

    # Different resolutions of icons support
    local icons_folders=$(ls "$squashfs_root/$APPLICATION_DEFAULT_ICON_PATH" 2>/dev/null)
    for icons_folder in $icons_folders; do
        if [[ "$icons_folder" != *"x"* ]]; then
            continue
        fi
        local icon_file=$(find "$squashfs_root/$APPLICATION_DEFAULT_ICON_PATH/$icons_folder" \( -type f -o -type l \) \( -name "*.png" -o -name "*.svg" \) 2>/dev/null | head -n 1)
        
        if [ -n "$icon_file" ] && [ -r "$icon_file" ]; then
            find_icon=1
            mkdir -p "$USER_ICONS_DIR/$icons_folder/apps"
            cp -L "$icon_file" "$USER_ICONS_DIR/$icons_folder/apps/$app_name.png"
            log_message "✓ Copied icon to: $USER_ICONS_DIR/$icons_folder/apps/${app_name}.png"
        fi
    done

    # Should return application name because it's default handling of icons by desktop environment
    if [ $find_icon -eq 1 ]; then
        # update gnome icon cache
        gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor >/dev/null 2>&1
        echo "$app_name"
        return 0
    fi

    # Look for icon files (.DirIcon first, then icon/logo, then any png/svg)
    local icon_file=""
    if [ -r "$squashfs_root/.DirIcon" ]; then
        icon_file="$squashfs_root/.DirIcon"
    else
        icon_file=$(find "$squashfs_root" \( -type f -o -type l \) \( -name "*.png" -o -name "*.svg" \) 2>/dev/null | grep -iE "(icon|logo)" | head -n 1)
    fi
    
    if [ -z "$icon_file" ]; then
        # If no icon with "icon" or "logo" in name, get any png/svg
        icon_file=$(find "$squashfs_root" \( -type f -o -type l \) \( -name "*.png" -o -name "*.svg" \) 2>/dev/null | head -n 1)
    fi
    
    if [ -n "$icon_file" ] && [ -r "$icon_file" ]; then
        cp -L "$icon_file" "$icon_path"
        echo "$icon_path"
        return 0
    else
        return 1
    fi
}

# Function to create desktop entry
create_desktop_entry() {
    local appimage_path="$1"
    local appimage_filename=$(basename "$appimage_path" .AppImage)
    local desktop_file="$DESKTOP_DIR/${appimage_filename}.desktop"
    
    # Make AppImage executable
    chmod +x "$appimage_path"
    
    # Extract AppImage once into a temporary directory (without running the app)
    # Only run --appimage-extract on Type 2 AppImages (magic bytes 414902 at offset 8);
    # Type 1 AppImages ignore --appimage-extract and would launch the GUI instead.
    local tmp_dir=$(mktemp -d)
    local squashfs_root="$tmp_dir/squashfs-root"
    local magic=$(dd if="$appimage_path" bs=1 skip=8 count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [ "$magic" = "414902" ]; then
        (cd "$tmp_dir" && "$appimage_path" --appimage-extract >/dev/null 2>&1)
    else
        log_message "Skipping extraction for non-Type-2 AppImage (magic: $magic): $appimage_filename"
    fi

    # Find bundled .desktop file inside the AppImage
    local bundled_desktop=$(find "$squashfs_root" -maxdepth 1 -name "*.desktop" 2>/dev/null | head -n 1)
    if [ -z "$bundled_desktop" ]; then
        bundled_desktop=$(find "$squashfs_root/usr/share/applications" -maxdepth 2 -name "*.desktop" 2>/dev/null | head -n 1)
    fi

    # Get StartupWMClass from bundled .desktop file
    local wm_class=$(extract_wm_class "$bundled_desktop")

    # Prefer Name= from bundled .desktop file, fallback to cleaned filename
    local appimage_name=""
    if [ -r "$bundled_desktop" ]; then
        appimage_name=$(grep -m 1 '^Name=' "$bundled_desktop" | cut -d'=' -f2- | tr -d '\r')
        appimage_name=$(clean_app_name "$appimage_name")
    fi
    if [ -z "$appimage_name" ]; then
        appimage_name=$(clean_app_name "$appimage_filename")
    fi

    log_message "Creating desktop entry for: $appimage_name (StartupWMClass: ${wm_class:-none})"
    
    # Try to extract icon
    local icon_path=$(extract_icon "$squashfs_root" "$appimage_filename")
    log_message "Icon path returned from extract_icon: $icon_path"

    # Clean up extracted files
    rm -rf "$tmp_dir"
    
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

    if [ -n "$wm_class" ]; then
        echo "StartupWMClass=$wm_class" >> "$desktop_file"
    fi
    
    chmod +x "$desktop_file"
    log_message "Desktop entry created: $desktop_file"
    
    # Update desktop database
    update-desktop-database "$DESKTOP_DIR" 2>/dev/null
}

# Function to clean app name (remove version numbers and architecture info)
clean_app_name() {
    local raw_name="$1"
    
    # Remove common patterns: duplicate markers, version numbers, architecture, OS tags, hashes, and trailing numbers
    local cleaned=$(echo "$raw_name" | sed -E 's/\([0-9]+\)$//' | \
                                        sed -E 's/[-_. ][vV]?[0-9]+\.[0-9]+.*//g' | \
                                        sed -E 's/[-_. ][vV][0-9]+.*//g' | \
                                        sed -E 's/[-_. ](x64|x86_64|x86-64|amd64|i386|i686|arm64|aarch64|armhf)//Ig' | \
                                        sed -E 's/[-_. ](linux|ubuntu|appimage|portable|latest|stable)//Ig' | \
                                        sed -E 's/[-_. ][0-9a-f]{7,}$//Ig' | \
                                        sed -E 's/[-_. ][0-9]+$//g' | \
                                        sed -E 's/[_-]/ /g' | \
                                        sed -E 's/  +/ /g' | \
                                        xargs)

    [ -z "$cleaned" ] && cleaned="$raw_name"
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
