#!/system/bin/sh
# Magisk Late Start Service Script
# Family Link Lock Cleanup Module

# Ensure boot has completed
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 5
done

# Wait extra time to let GMS and system services stabilize
sleep 10

TAG="FamilyLockModule"
MODDIR="/data/adb/modules/familylink-cleanup"

# Fallback to the current script's directory if the module directory does not exist
if [ ! -d "$MODDIR" ]; then
    MODDIR=$(dirname "$0")
fi

# Initialize State Machine File in /data/adb (safely resets to UNLOCKED on boot)
STATE_FILE="/data/adb/familylock_state"
echo "UNLOCKED" > "$STATE_FILE"

# Start the local Web UI server on port 8080
BUSYBOX="/data/adb/magisk/busybox"
if [ ! -f "$BUSYBOX" ]; then
    BUSYBOX="busybox"
fi

if [ -d "$MODDIR/webroot" ]; then
    log -t "$TAG" "Starting Web UI server on port 8080..."
    # Ensure correct permissions for the webroot and cgi-bin
    chmod -R 755 "$MODDIR/webroot"
    [ -f "$MODDIR/net_firewall.sh" ] && chmod 755 "$MODDIR/net_firewall.sh"
    [ -f "$MODDIR/fl_monitor.sh" ] && chmod 755 "$MODDIR/fl_monitor.sh"
    [ -f "$MODDIR/local_tracker.sh" ] && chmod 755 "$MODDIR/local_tracker.sh"
    [ -f "$MODDIR/fl_reader.dex" ] && chmod 644 "$MODDIR/fl_reader.dex"
    # Kill any existing server on port 8080 to prevent conflicts
    pkill -f "httpd -p 8080" >/dev/null 2>&1
    # Start server
    $BUSYBOX httpd -p 8080 -h "$MODDIR/webroot" >/dev/null 2>&1
else
    log -t "$TAG" "Warning: webroot not found at $MODDIR/webroot"
fi

if [ -f "$MODDIR/net_firewall.sh" ]; then
    . "$MODDIR/net_firewall.sh"
    sync_net_firewall
fi

# Optional Tailscale daemon (userspace-networking, invisible to Android UI)
TS_DIR="/data/adb/tailscale"
start_tailscaled() {
    if [ -x "$TS_DIR/tailscaled" ] && [ -x "$TS_DIR/tailscale" ]; then
        log -t "$TAG" "Starting tailscaled (userspace-networking)..."
        pkill -f "$TS_DIR/tailscaled" >/dev/null 2>&1
        rm -f "$TS_DIR/tailscaled.sock"
        mkdir -p "$TS_DIR/cache" 2>/dev/null
        HOME="$TS_DIR" XDG_CACHE_HOME="$TS_DIR/cache" SSL_CERT_DIR=/system/etc/security/cacerts \
        "$TS_DIR/tailscaled" \
            --tun=userspace-networking \
            --state="$TS_DIR/tailscaled.state" \
            --socket="$TS_DIR/tailscaled.sock" \
            </dev/null >/dev/null 2>&1 &
        (
            sleep 4
            if [ -f "$TS_DIR/tailscaled.state" ] && [ -s "$TS_DIR/tailscaled.state" ]; then
                HOME="$TS_DIR" SSL_CERT_DIR=/system/etc/security/cacerts "$TS_DIR/tailscale" --socket="$TS_DIR/tailscaled.sock" up --hostname="kid-phone" </dev/null >/dev/null 2>&1
            elif [ -f "$TS_DIR/authkey" ]; then
                ts_key=$(cat "$TS_DIR/authkey" 2>/dev/null | tr -d '\r\n ')
                [ -n "$ts_key" ] && HOME="$TS_DIR" SSL_CERT_DIR=/system/etc/security/cacerts "$TS_DIR/tailscale" --socket="$TS_DIR/tailscaled.sock" up --authkey="$ts_key" --hostname="kid-phone" </dev/null >/dev/null 2>&1
            fi
        ) &
    fi
}
start_tailscaled

if [ -f "$MODDIR/fl_monitor.sh" ]; then
    . "$MODDIR/fl_monitor.sh"
    read_webhook_conf
    scan_familylink_policy force >/dev/null 2>&1 &
fi

LT_LOADED=0
if [ -f "$MODDIR/local_tracker.sh" ]; then
    . "$MODDIR/local_tracker.sh"
    lt_init_ram
    LT_LOADED=1
fi

# Permanent Bubble Block: Disable notification bubbles globally on boot
log -t "$TAG" "Disabling notification bubbles globally..."
settings put secure notification_bubbles 0 >/dev/null 2>&1

SCREEN_TIMEOUT_FILE="/data/adb/familylock_screen_timeout"
if [ ! -f "$SCREEN_TIMEOUT_FILE" ]; then
    echo "120000" > "$SCREEN_TIMEOUT_FILE"
fi

sync_screen_timeout() {
    target_to=$(cat "$SCREEN_TIMEOUT_FILE" 2>/dev/null | tr -d '\r\n ')
    [ -z "$target_to" ] && target_to="120000"
    if [ "$target_to" -gt 0 ] 2>/dev/null; then
        cur_to=$(settings get system screen_off_timeout </dev/null 2>/dev/null | tr -d '\r\n ')
        cur_stay=$(settings get global stay_on_while_plugged_in </dev/null 2>/dev/null | tr -d '\r\n ')
        if [ "$cur_to" != "$target_to" ]; then
            settings put system screen_off_timeout "$target_to" </dev/null >/dev/null 2>&1
            log -t "$TAG" "Screen timeout enforced: ${target_to}ms (was ${cur_to})"
        fi
        if [ -n "$cur_stay" ] && [ "$cur_stay" != "0" ]; then
            settings put global stay_on_while_plugged_in 0 </dev/null >/dev/null 2>&1
        fi
    fi
}
sync_screen_timeout

BG_BLOCK_FILE="/data/adb/familylock_bg_block.txt"
if [ ! -f "$BG_BLOCK_FILE" ]; then
    echo "com.spotify.music" > "$BG_BLOCK_FILE"
fi

GUARD_LOG_FILE="/data/adb/familylock_guard.log"

normalize_component() {
    comp="$1"
    pkg="${comp%%/*}"
    cls="${comp#*/}"
    case "$cls" in
        .*) cls="${pkg}${cls}" ;;
    esac
    echo "${pkg}|${cls}"
}

log_guard_event() {
    g_lock_state="$1"
    g_comp="$2"
    g_action="$3"
    g_result="$4"
    g_ts=$(date '+%Y-%m-%d %H:%M:%S')
    echo "${g_ts}|${g_lock_state}|${g_comp}|${g_action}|${g_result}" >> "$GUARD_LOG_FILE" 2>/dev/null
    if [ -f "$GUARD_LOG_FILE" ]; then
        g_lines=$(wc -l < "$GUARD_LOG_FILE" 2>/dev/null)
        if [ "${g_lines:-0}" -gt 300 ]; then
            tail -n 200 "$GUARD_LOG_FILE" > "${GUARD_LOG_FILE}.tmp" 2>/dev/null && mv "${GUARD_LOG_FILE}.tmp" "$GUARD_LOG_FILE" 2>/dev/null
        fi
    fi
    log -t "$TAG" "Guard[${g_lock_state}] ${g_comp} -> ${g_action} (${g_result})"
}

is_monitored_bypass_activity() {
    g_pkg="$1"
    g_cls="$2"
    if [ "$g_pkg" = "com.google.android.gms" ]; then
        case "$g_cls" in
            com.google.android.gms.feedback.FeedbackAlohaActivity|\
            com.google.android.gms.googlehelp.helpactivities.HelpActivity|\
            com.google.android.gms.octarine.ui.OctarineWebviewActivity|\
            com.google.android.gms.octarine.ui.OctarineActivity)
                return 0
                ;;
        esac
    fi
    return 1
}

is_pkg_running() {
    pidof "$1" >/dev/null 2>&1 && return 0
    ps -A -o ARGS 2>/dev/null | grep -q "^$1$" && return 0
    return 1
}

enforce_bg_appops() {
    appops set "$1" RUN_ANY_IN_BACKGROUND ignore </dev/null >/dev/null 2>&1
    appops set "$1" RUN_IN_BACKGROUND ignore </dev/null >/dev/null 2>&1
    appops set "$1" START_FOREGROUND ignore </dev/null >/dev/null 2>&1
}

if [ -f "$BG_BLOCK_FILE" ]; then
    bg_pkgs=$(grep -v '^[[:space:]]*#' "$BG_BLOCK_FILE" 2>/dev/null | tr '\r\n' ' ')
    for bpkg in $bg_pkgs; do
        [ -z "$bpkg" ] && continue
        enforce_bg_appops "$bpkg"
    done
fi

log -t "$TAG" "Initializing AppOps overlay restrictions..."
EXCLUDED_PACKAGES="com.google.android.gms com.google.android.apps.kids.familylinkhelper com.miui.home com.familylock.module com.android.vending com.google.android.gsf"
WHITELIST_FILE="/data/adb/familylock_whitelist.txt"
if [ -f "$WHITELIST_FILE" ]; then
    while read -r line; do
        line=$(echo "$line" | xargs)
        [ -z "$line" ] && continue
        echo "$line" | grep -q "^#" && continue
        EXCLUDED_PACKAGES="$EXCLUDED_PACKAGES $line"
    done < "$WHITELIST_FILE"
fi

packages=$(pm list packages -3 | cut -d: -f2)
for pkg in $packages; do
    [ -z "$pkg" ] && continue
    exclude=false
    for expkg in $EXCLUDED_PACKAGES; do
        if [ "$pkg" = "$expkg" ]; then
            exclude=true
            break
        fi
    done
    if [ "$exclude" = false ]; then
        appops set "$pkg" SYSTEM_ALERT_WINDOW ignore >/dev/null 2>&1
        appops set "$pkg" 10020 ignore >/dev/null 2>&1
        appops set "$pkg" 10021 ignore >/dev/null 2>&1
    else
        appops set "$pkg" SYSTEM_ALERT_WINDOW default >/dev/null 2>&1
        appops set "$pkg" 10020 default >/dev/null 2>&1
        appops set "$pkg" 10021 default >/dev/null 2>&1
    fi
done

# Start background overlay/popup enforcer loop to prevent users/apps from manually granting/enabling overlay permissions
(
    mon_tick=0
    while true; do
        sleep 5
        mon_tick=$((mon_tick + 1))

        if [ "$mon_tick" -ge 12 ]; then
            mon_tick=0
            if [ -f "$MODDIR/fl_monitor.sh" ]; then
                ( . "$MODDIR/fl_monitor.sh"; scan_familylink_policy ) >/dev/null 2>&1 &
            fi
            if [ -x "$TS_DIR/tailscaled" ] && ! pidof tailscaled >/dev/null 2>&1; then
                start_tailscaled
            fi
        fi
        
        if [ -f "$MODDIR/net_firewall.sh" ]; then
            . "$MODDIR/net_firewall.sh"
            sync_net_firewall
        fi

        sync_screen_timeout

        # Read whitelist
        EXCLUDED_PACKAGES="com.google.android.gms com.google.android.apps.kids.familylinkhelper com.miui.home com.familylock.module com.android.vending com.google.android.gsf"
        WHITELIST_FILE="/data/adb/familylock_whitelist.txt"
        if [ -f "$WHITELIST_FILE" ]; then
            while read -r line; do
                line=$(echo "$line" | xargs)
                [ -z "$line" ] && continue
                echo "$line" | grep -q "^#" && continue
                EXCLUDED_PACKAGES="$EXCLUDED_PACKAGES $line"
            done < "$WHITELIST_FILE"
        fi
        
        # Query currently allowed overlay permissions
        allowed_apps=$(appops query-op SYSTEM_ALERT_WINDOW allow 2>/dev/null)
        allowed_apps="$allowed_apps $(appops query-op 10020 allow 2>/dev/null)"
        allowed_apps="$allowed_apps $(appops query-op 10021 allow 2>/dev/null)"
        
        # Sort and deduplicate
        unique_apps=$(echo $allowed_apps | tr ' ' '\n' | sort -u)
        
        for pkg in $unique_apps; do
            [ -z "$pkg" ] && continue
            
            # Check if it is a user app installed in /data
            if pm path "$pkg" 2>/dev/null | grep -q "^package:/data/"; then
                # Check exclusion list
                exclude=false
                for expkg in $EXCLUDED_PACKAGES; do
                    if [ "$pkg" = "$expkg" ]; then
                        exclude=true
                        break
                    fi
                done
                
                if [ "$exclude" = false ]; then
                    log -t "$TAG" "Auto-enforcing overlay block on user app: $pkg"
                    appops set "$pkg" SYSTEM_ALERT_WINDOW ignore >/dev/null 2>&1
                    appops set "$pkg" 10020 ignore >/dev/null 2>&1
                    appops set "$pkg" 10021 ignore >/dev/null 2>&1
                    
                    # Force stop immediately to dismiss any active floating windows/bubbles
                    am force-stop "$pkg" >/dev/null 2>&1
                fi
            fi
        done

        # --- Family Link Lock & Background/Widget Media Enforcer ---
        fg_act=$(dumpsys activity activities 2>/dev/null | grep -E "mResumedActivity|topResumedActivity|ResumedActivity")
        win_dump=$(dumpsys window 2>/dev/null)
        fg_win=$(printf '%s\n' "$win_dump" | grep -E "mCurrentFocus|mFocusedApp")
        fg_all="$fg_act $fg_win"

        is_fl_locked=false
        if echo "$fg_all" | grep -qE "com\.google\.android\.apps\.kids\.familylinkhelper|com\.google\.android\.gms\.kids"; then
            is_fl_locked=true
        fi

        is_screen_off=false
        if dumpsys power 2>/dev/null | grep -qE "mWakefulness=(Asleep|Dozing)"; then
            is_screen_off=true
        fi

        is_keyguard=false
        if printf '%s\n' "$win_dump" | grep -qE "isStatusBarKeyguard=true|mDreamingLockscreen=true|showingAndNotOccluded=true"; then
            is_keyguard=true
        fi

        if [ "$LT_LOADED" = "1" ]; then
            lt_track_tick "$fg_all" "$is_screen_off" "$is_fl_locked" "$is_keyguard"
        fi

        # Safe Home redirect for verified GMS WebView bypass Activities during lock hours only
        # Does NOT kill, force-stop, or disable com.google.android.gms or any Google component.
        is_net_locked=false
        if [ "$(cat /data/adb/familylock_net_active 2>/dev/null | tr -d '\r\n ')" = "1" ]; then
            is_net_locked=true
        fi
        if [ "$is_net_locked" = true ] && [ "$is_screen_off" = false ] && [ "$is_fl_locked" = false ]; then
            resumed_comp=$(echo "$fg_act" | grep -oE '[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)+/[a-zA-Z0-9_.$]+' | head -n1)
            focused_app_comp=$(echo "$fg_win" | grep "mFocusedApp=" | grep -oE '[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)+/[a-zA-Z0-9_.$]+' | head -n1)
            if [ -n "$resumed_comp" ]; then
                norm_res=$(normalize_component "$resumed_comp")
                resumed_pkg="${norm_res%%|*}"
                resumed_cls="${norm_res#*|}"
                focused_app_pkg=""
                if [ -n "$focused_app_comp" ]; then
                    focused_app_pkg="${focused_app_comp%%/*}"
                fi
                if is_monitored_bypass_activity "$resumed_pkg" "$resumed_cls"; then
                    if [ -z "$focused_app_pkg" ] || [ "$focused_app_pkg" = "$resumed_pkg" ]; then
                        type read_net_conf >/dev/null 2>&1 && read_net_conf
                        lock_state="NET_LOCKED(${NET_MODE:-UNKNOWN}:${NET_START:-?}-${NET_END:-?})"
                        am start -a android.intent.action.MAIN -c android.intent.category.HOME </dev/null >/dev/null 2>&1
                        act_rc=$?
                        action_taken="REDIRECT_HOME(am_start)"
                        if [ "$act_rc" -ne 0 ]; then
                            input keyevent KEYCODE_HOME </dev/null >/dev/null 2>&1
                            act_rc=$?
                            action_taken="REDIRECT_HOME(keyevent_fallback)"
                        fi
                        log_guard_event "$lock_state" "${resumed_pkg}/${resumed_cls}" "$action_taken" "rc=${act_rc}"
                    fi
                fi
            fi
        fi

        # 1. When Family Link lockscreen is active, stop Spotify and any active 3rd-party media sessions
        if [ "$is_fl_locked" = true ]; then
            if is_pkg_running "com.spotify.music"; then
                log -t "$TAG" "Family Link locked: force-stopping com.spotify.music"
                am force-stop "com.spotify.music" >/dev/null 2>&1
            fi
            media_pkgs=$(dumpsys media_session 2>/dev/null | grep -oE "package=[a-zA-Z0-9._]+" | cut -d= -f2 | sort -u)
            for mpkg in $media_pkgs; do
                [ -z "$mpkg" ] && continue
                if pm path "$mpkg" 2>/dev/null | grep -q "^package:/data/"; then
                    is_excl=false
                    for expkg in $EXCLUDED_PACKAGES; do
                        [ "$mpkg" = "$expkg" ] && is_excl=true && break
                    done
                    if [ "$is_excl" = false ] && is_pkg_running "$mpkg"; then
                        log -t "$TAG" "Family Link locked: force-stopping active media app $mpkg"
                        am force-stop "$mpkg" >/dev/null 2>&1
                    fi
                fi
            done
        fi

        # 2. Enforce foreground-only execution for BG-blocked apps (blocks widget/background playback)
        if [ -f "$BG_BLOCK_FILE" ]; then
            bg_pkgs=$(grep -v '^[[:space:]]*#' "$BG_BLOCK_FILE" 2>/dev/null | tr '\r\n' ' ')
            for bpkg in $bg_pkgs; do
                [ -z "$bpkg" ] && continue

                enforce_bg_appops "$bpkg"
                if is_pkg_running "$bpkg"; then
                    if [ "$is_fl_locked" = true ] || [ "$is_screen_off" = true ] || ! echo "$fg_all" | grep -q "$bpkg"; then
                        log -t "$TAG" "BG/Widget block: force-stopping $bpkg"
                        am force-stop "$bpkg" </dev/null >/dev/null 2>&1
                    elif dumpsys package "$bpkg" </dev/null 2>/dev/null | grep -q "suspended=true"; then
                        log -t "$TAG" "Package suspended by Family Link: force-stopping $bpkg"
                        am force-stop "$bpkg" </dev/null >/dev/null 2>&1
                    fi
                fi
            done
        fi
    done
) &
