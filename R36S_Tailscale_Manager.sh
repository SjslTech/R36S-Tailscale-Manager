#!/bin/bash

# --- Initial Setup ---
if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

SCRIPT_PATH=$(readlink -f "$0")
SCRIPT_NAME=$(basename "$SCRIPT_PATH")
CURR_TTY="/dev/tty1"
REAL_USER=${SUDO_USER:-$USER}

exec > $CURR_TTY 2>&1
printf "\033c" > "$CURR_TTY"
export TERM=linux
export XDG_RUNTIME_DIR="/run/user/$(id -u)"

# Controller Setup (gptokeyb)
pkill -9 -f gptokeyb || true
if [ -f "/opt/inttools/gptokeyb" ]; then
    [[ -e /dev/uinput ]] && chmod 666 /dev/uinput 2>/dev/null || true
    export SDL_GAMECONTROLLERCONFIG_FILE="/opt/inttools/gamecontrollerdb.txt"
    /opt/inttools/gptokeyb -1 "$SCRIPT_NAME" -c "/opt/inttools/keys.gptk" >/dev/null 2>&1 &
fi

# --- Functions ---

ExitScript() {
    pkill -f "gptokeyb -1 $SCRIPT_NAME" || true
    printf "\033c\e[?25h" > "$CURR_TTY"
    exit 0
}
trap ExitScript EXIT SIGINT SIGTERM
printf "\e[?25l" > "$CURR_TTY"

ShowStatus() {
    if ! command -v tailscale &> /dev/null; then
        dialog --msgbox "Tailscale is not installed." 10 40
        return
    fi
    
    local TS_IP=$(timeout 2s tailscale ip -4 2>/dev/null)
    local TS_STATUS=$(timeout 2s tailscale status --peers=false 2>/dev/null)
    
    if [ -z "$TS_IP" ]; then
        dialog --msgbox "Tailscale is OFFLINE or UNLINKED." 10 50
    else
        dialog --msgbox "Tailscale is ONLINE\n\nIP: $TS_IP\n\nStatus:\n$TS_STATUS" 15 60
    fi
}

InstallTailscale() {
    dialog --infobox "Downloading and installing Tailscale...\nThis may take a moment." 5 50
    curl -fsSL https://tailscale.com/install.sh | sh >/dev/null 2>&1
    
    if [ $? -eq 0 ]; then
        dialog --infobox "Starting Tailscale and fetching Link URL..." 5 50
        
        # Start Tailscale in background to capture the login URL
        tailscale up > /tmp/ts_auth 2>&1 &
        
        # Wait up to 15 seconds for the URL to be generated
        local COUNTER=0
        local AUTH_URL=""
        while [ $COUNTER -lt 15 ]; do
            # Extract URL and strip any trailing punctuation (like periods)
            AUTH_URL=$(grep -o 'https://login.tailscale.com/a/[^ ]*' /tmp/ts_auth | sed 's/[[:punct:]]$//' | head -n 1)
            if [ -n "$AUTH_URL" ]; then break; fi
            sleep 1
            ((COUNTER++))
        done
        
        if [ -n "$AUTH_URL" ]; then
            # Display Auth Link in Red
            dialog --colors --title " LINK YOUR DEVICE " \
                   --msgbox "\nVisit this URL on your phone or PC:\n\n\Z1$AUTH_URL\Zn\n\nPress OK once you have authorized the device." 12 75
        else
            dialog --msgbox "Tailscale started, but the link timed out.\nPlease try selecting 'Install/Link' again." 10 55
        fi
        rm -f /tmp/ts_auth
    else
        dialog --msgbox "Installation failed. Check your internet connection." 10 45
    fi
}

UninstallTailscale() {
    dialog --yesno "Are you sure you want to completely remove Tailscale?" 10 45
    [ $? -ne 0 ] && return
    
    dialog --infobox "Removing Tailscale and configurations..." 3 45
    systemctl stop tailscaled 2>/dev/null
    apt-get remove -y tailscale 2>/dev/null
    rm -rf /var/lib/tailscale /etc/tailscale
    dialog --msgbox "Tailscale has been fully removed." 10 40
}

# --- Main Menu ---

while true; do
    MAIN_CHOICE=$(dialog --colors --backtitle "R36S Tailscale Manager by SjslTech" --title " MAIN MENU " \
        --menu "Select an option:" 15 50 6 \
        1 "Check Status / View IP" \
        2 "Install / Link (Show URL)" \
        3 "Stop Tailscale Service" \
        4 "Start Tailscale Service" \
        5 "Uninstall Tailscale" \
        6 "Exit" --output-fd 1)

    case "$MAIN_CHOICE" in
        1) ShowStatus ;;
        2) InstallTailscale ;;
        3) 
            systemctl stop tailscaled
            dialog --infobox "Service Stopped." 3 30 ; sleep 1
            ;;
        4) 
            systemctl start tailscaled
            dialog --infobox "Service Started." 3 30 ; sleep 1
            ;;
        5) UninstallTailscale ;;
        6|*) ExitScript ;;
    esac
done
