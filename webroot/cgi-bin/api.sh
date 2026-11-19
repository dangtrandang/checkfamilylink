#!/system/bin/sh
# Family Link Lock Cleanup - api.sh CGI Script
# Handles HTTP API requests for overlay permission management

echo "Content-Type: application/json"
echo "Access-Control-Allow-Origin: *"
echo "Cache-Control: no-cache, no-store, must-revalidate"
echo ""

# Parse QUERY_STRING parameters (e.g. action=list&pw=meocon0301)
ACTION=$(echo "$QUERY_STRING" | grep -oE "action=[a-zA-Z0-9_]+" | cut -d= -f2)
PACKAGE=$(echo "$QUERY_STRING" | grep -oE "package=[a-zA-Z0-9._]+" | cut -d= -f2)
PW=$(echo "$QUERY_STRING" | grep -oE "pw=[a-zA-Z0-9_]+" | cut -d= -f2)
NET_MODE_PARAM=$(echo "$QUERY_STRING" | grep -oE "mode=[a-zA-Z]+" | cut -d= -f2)
NET_START_PARAM=$(echo "$QUERY_STRING" | grep -oE "start=[0-9:%A-Fa-f]+" | cut -d= -f2 | sed 's/%3A/:/g; s/%3a/:/g')
NET_END_PARAM=$(echo "$QUERY_STRING" | grep -oE "end=[0-9:%A-Fa-f]+" | cut -d= -f2 | sed 's/%3A/:/g; s/%3a/:/g')

MODDIR="/data/adb/modules/familylink-cleanup"
if [ ! -f "$MODDIR/net_firewall.sh" ]; then
    SCRIPT_DIR=$(dirname "$0")
    MODDIR=$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd)
fi

if [ "$PW" != "meocon0301" ]; then
    echo "{"
    echo "  \"status\": \"error\","
    echo "  \"message\": \"Unauthorized: Invalid password\""
    echo "}"
    exit 0
fi

WHITELIST_FILE="/data/adb/familylock_whitelist.txt"
NET_WHITELIST_FILE="/data/adb/familylock_net_whitelist.txt"

# Whitelist default system packages
EXCLUDED_PACKAGES="com.google.android.gms com.google.android.apps.kids.familylinkhelper com.miui.home com.familylock.module com.android.vending com.google.android.gsf"

is_whitelisted() {
    for expkg in $EXCLUDED_PACKAGES; do
        if [ "$1" = "$expkg" ]; then
            return 0
        fi
    done
    if [ -f "$WHITELIST_FILE" ]; then
        if grep -q "^$1$" "$WHITELIST_FILE"; then
            return 0
        fi
    fi
    return 1
}

is_net_whitelisted() {
    if [ -f "$NET_WHITELIST_FILE" ]; then
        if grep -q "^$1$" "$NET_WHITELIST_FILE"; then
            return 0
        fi
    fi
    return 1
}

# Ensure whitelist files exist
touch "$WHITELIST_FILE"
touch "$NET_WHITELIST_FILE"

if [ "$ACTION" = "list" ]; then
    MOD_VERSION="v1.2.0"
    if [ -f "$MODDIR/module.prop" ]; then
        v=$(grep "^version=" "$MODDIR/module.prop" | cut -d= -f2 | tr -d '\r\n')
        [ -n "$v" ] && MOD_VERSION="$v"
    fi

    # Return JSON containing all third-party apps, marking overlay capability and net whitelist
    echo "{"
    echo "  \"status\": \"success\","
    echo "  \"version\": \"$MOD_VERSION\","
    echo "  \"apps\": ["

    first=true
    pm list packages -3 | cut -d: -f2 | sort | while read -r pkg; do
        [ -z "$pkg" ] && continue

        # Skip core/system excluded packages (Family Link, GMS, etc. must always stay allowed)
        is_excluded=false
        for expkg in $EXCLUDED_PACKAGES; do
            if [ "$pkg" = "$expkg" ]; then
                is_excluded=true
                break
            fi
        done
        [ "$is_excluded" = true ] && continue

        if [ "$first" = true ]; then
            first=false
        else
            echo ","
        fi

        if dumpsys package "$pkg" 2>/dev/null | grep -q "android.permission.SYSTEM_ALERT_WINDOW"; then
            has_overlay="true"
            op_status=$(appops get "$pkg" SYSTEM_ALERT_WINDOW 2>/dev/null)
            if echo "$op_status" | grep -qE "ignore|deny"; then
                enabled="false"
            else
                enabled="true"
            fi
        else
            has_overlay="false"
            enabled="false"
        fi

        if is_whitelisted "$pkg"; then
            whitelisted="true"
        else
            whitelisted="false"
        fi

        if is_net_whitelisted "$pkg"; then
            net_whitelisted="true"
        else
            net_whitelisted="false"
        fi

        echo "    { \"package\": \"$pkg\", \"has_overlay\": $has_overlay, \"whitelisted\": $whitelisted, \"enabled\": $enabled, \"net_whitelisted\": $net_whitelisted }"
    done

    echo "  ]"
    echo "}"

elif [ "$ACTION" = "toggle" ] && [ -n "$PACKAGE" ]; then
    # Check if it is a system default package (cannot toggle system packages)
    is_system=false
    for expkg in $EXCLUDED_PACKAGES; do
        if [ "$PACKAGE" = "$expkg" ]; then
            is_system=true
            break
        fi
    done

    if [ "$is_system" = false ]; then
        if grep -q "^$PACKAGE$" "$WHITELIST_FILE" 2>/dev/null; then
            # Remove from whitelist - block overlay
            grep -v "^$PACKAGE$" "$WHITELIST_FILE" > "${WHITELIST_FILE}.tmp"
            mv "${WHITELIST_FILE}.tmp" "$WHITELIST_FILE"
            status="removed"
            # Immediately block overlays/bubbles
            appops set "$PACKAGE" SYSTEM_ALERT_WINDOW ignore >/dev/null 2>&1
            appops set "$PACKAGE" 10020 ignore >/dev/null 2>&1
            appops set "$PACKAGE" 10021 ignore >/dev/null 2>&1
            am force-stop "$PACKAGE" >/dev/null 2>&1
        else
            # Add to whitelist - allow overlay
            echo "$PACKAGE" >> "$WHITELIST_FILE"
            status="added"
            # Immediately restore overlays/bubbles to default
            appops set "$PACKAGE" SYSTEM_ALERT_WINDOW default >/dev/null 2>&1
            appops set "$PACKAGE" 10020 default >/dev/null 2>&1
            appops set "$PACKAGE" 10021 default >/dev/null 2>&1
        fi
        echo "{ \"status\": \"success\", \"package\": \"$PACKAGE\", \"action\": \"$status\" }"
    else
        echo "{ \"status\": \"error\", \"message\": \"Cannot modify system default packages\" }"
    fi
elif [ "$ACTION" = "net_toggle" ] && [ -n "$PACKAGE" ]; then
    if grep -q "^$PACKAGE$" "$NET_WHITELIST_FILE" 2>/dev/null; then
        grep -v "^$PACKAGE$" "$NET_WHITELIST_FILE" > "${NET_WHITELIST_FILE}.tmp"
        mv "${NET_WHITELIST_FILE}.tmp" "$NET_WHITELIST_FILE"
        status="removed"
    else
        echo "$PACKAGE" >> "$NET_WHITELIST_FILE"
        status="added"
    fi
    if [ -f "$MODDIR/net_firewall.sh" ]; then
        . "$MODDIR/net_firewall.sh"
        if [ "$(should_lock_net)" = "1" ]; then
            apply_net_lock
        fi
    fi
    echo "{ \"status\": \"success\", \"package\": \"$PACKAGE\", \"action\": \"$status\" }"
elif [ "$ACTION" = "net_status" ]; then
    if [ -f "$MODDIR/net_firewall.sh" ]; then
        . "$MODDIR/net_firewall.sh"
        read_net_conf
        locked=$(should_lock_net)
        now_hm=$(date +%H:%M)
        echo "{ \"status\": \"success\", \"mode\": \"$NET_MODE\", \"start\": \"$NET_START\", \"end\": \"$NET_END\", \"locked\": $([ "$locked" = "1" ] && echo "true" || echo "false"), \"current_time\": \"$now_hm\" }"
    else
        echo "{ \"status\": \"error\", \"message\": \"net_firewall.sh not found\" }"
    fi
elif [ "$ACTION" = "net_set" ]; then
    if [ -f "$MODDIR/net_firewall.sh" ]; then
        . "$MODDIR/net_firewall.sh"
        read_net_conf
        case "$NET_MODE_PARAM" in
            AUTO|LOCK|OFF) NET_MODE="$NET_MODE_PARAM" ;;
        esac
        if echo "$NET_START_PARAM" | grep -qE "^([01][0-9]|2[0-3]):[0-5][0-9]$"; then
            NET_START="$NET_START_PARAM"
        fi
        if echo "$NET_END_PARAM" | grep -qE "^([01][0-9]|2[0-3]):[0-5][0-9]$"; then
            NET_END="$NET_END_PARAM"
        fi
        cat <<EOF > "$NET_CONF"
NET_MODE=$NET_MODE
NET_START=$NET_START
NET_END=$NET_END
EOF
        sync_net_firewall
        locked=$(should_lock_net)
        now_hm=$(date +%H:%M)
        echo "{ \"status\": \"success\", \"mode\": \"$NET_MODE\", \"start\": \"$NET_START\", \"end\": \"$NET_END\", \"locked\": $([ "$locked" = "1" ] && echo "true" || echo "false"), \"current_time\": \"$now_hm\" }"
    else
        echo "{ \"status\": \"error\", \"message\": \"net_firewall.sh not found\" }"
    fi
else
    echo "{ \"status\": \"error\", \"message\": \"Invalid action or missing parameters\" }"
fi
