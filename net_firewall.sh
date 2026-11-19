#!/system/bin/sh
# Family Link Lock Cleanup - Root Internet Firewall Helper
# Blocks all IPv4/IPv6 network traffic (including FORWARD/hotspot) except:
#   - Loopback (localhost:8080 Web UI)
#   - Core system daemons (UID 0-9999)
#   - Family Link & Google Play Services (familylinkhelper, gms, gsf)

NET_CONF="/data/adb/familylock_net.conf"
NET_ACTIVE_FILE="/data/adb/familylock_net_active"
NET_WHITELIST_FILE="/data/adb/familylock_net_whitelist.txt"
CHAIN="FL_NET_LOCK"
FWD_CHAIN="FL_NET_LOCK_FWD"
ALLOWED_NET_PKGS="com.google.android.apps.kids.familylinkhelper com.google.android.gms com.google.android.gsf com.android.captiveportallogin com.google.android.apps.wellbeing com.android.vending com.google.android.ext.services com.google.android.configupdater"

IPT_WAIT=""
if iptables -w -L OUTPUT -n >/dev/null 2>&1; then
    IPT_WAIT="-w"
fi

init_net_conf() {
    if [ ! -f "$NET_CONF" ]; then
        cat <<'EOF' > "$NET_CONF"
NET_MODE=OFF
NET_START=22:00
NET_END=06:00
EOF
    fi
}

read_net_conf() {
    init_net_conf
    NET_MODE="OFF"
    NET_START="22:00"
    NET_END="06:00"
    while IFS='=' read -r k v; do
        v=$(echo "$v" | tr -d '\r\n ')
        case "$k" in
            NET_MODE) [ -n "$v" ] && NET_MODE="$v" ;;
            NET_START) [ -n "$v" ] && NET_START="$v" ;;
            NET_END) [ -n "$v" ] && NET_END="$v" ;;
        esac
    done < "$NET_CONF"
}

hm_to_mins() {
    h=$(echo "$1" | cut -d: -f1 | sed 's/^0*//')
    m=$(echo "$1" | cut -d: -f2 | sed 's/^0*//')
    [ -z "$h" ] && h=0
    [ -z "$m" ] && m=0
    echo $((h * 60 + m))
}

should_lock_net() {
    read_net_conf
    case "$NET_MODE" in
        LOCK)
            echo "1"
            return
            ;;
        OFF)
            echo "0"
            return
            ;;
        AUTO)
            now_hm=$(date +%H:%M)
            now_mins=$(hm_to_mins "$now_hm")
            start_mins=$(hm_to_mins "$NET_START")
            end_mins=$(hm_to_mins "$NET_END")

            if [ "$start_mins" -lt "$end_mins" ]; then
                if [ "$now_mins" -ge "$start_mins" ] && [ "$now_mins" -lt "$end_mins" ]; then
                    echo "1"
                else
                    echo "0"
                fi
            elif [ "$start_mins" -gt "$end_mins" ]; then
                # Overnight schedule (e.g. 22:00 -> 06:00)
                if [ "$now_mins" -ge "$start_mins" ] || [ "$now_mins" -lt "$end_mins" ]; then
                    echo "1"
                else
                    echo "0"
                fi
            else
                echo "0"
            fi
            return
            ;;
        *)
            echo "0"
            return
            ;;
    esac
}

get_pkg_uid() {
    pkg="$1"
    uid=""
    if [ -r /data/system/packages.list ]; then
        uid=$(awk -v p="$pkg" '$1 == p { print $2; exit }' /data/system/packages.list 2>/dev/null)
    fi
    if [ -z "$uid" ]; then
        uid=$(dumpsys package "$pkg" 2>/dev/null | grep -m1 "userId=" | sed 's/.*userId=\([0-9]*\).*/\1/')
    fi
    echo "$uid"
}

apply_net_lock_tool() {
    tool="$1"

    # Detach existing hooks if present
    while "$tool" $IPT_WAIT -D OUTPUT -j "$CHAIN" >/dev/null 2>&1; do :; done
    "$tool" $IPT_WAIT -F "$CHAIN" >/dev/null 2>&1
    "$tool" $IPT_WAIT -N "$CHAIN" >/dev/null 2>&1

    # Always allow loopback (localhost:8080 Web UI & local IPC)
    "$tool" $IPT_WAIT -A "$CHAIN" -o lo -j RETURN >/dev/null 2>&1
    # Allow core Linux/Android system daemons (root, system, netd, dns, wifi, radio)
    "$tool" $IPT_WAIT -A "$CHAIN" -m owner --uid-owner 0-9999 -j RETURN >/dev/null 2>&1

    # Allow only Family Link & Google Play Services
    for pkg in $ALLOWED_NET_PKGS; do
        uid=$(get_pkg_uid "$pkg")
        if [ -n "$uid" ]; then
            "$tool" $IPT_WAIT -A "$CHAIN" -m owner --uid-owner "$uid" -j RETURN >/dev/null 2>&1
        fi
    done

    # Allow user-whitelisted internet apps (if any)
    if [ -f "$NET_WHITELIST_FILE" ]; then
        while read -r line; do
            line=$(echo "$line" | tr -d '\r\n ')
            [ -z "$line" ] && continue
            echo "$line" | grep -q "^#" && continue
            uid=$(get_pkg_uid "$line")
            if [ -n "$uid" ]; then
                "$tool" $IPT_WAIT -A "$CHAIN" -m owner --uid-owner "$uid" -j RETURN >/dev/null 2>&1
            fi
        done < "$NET_WHITELIST_FILE"
    fi

    # Block only app UIDs (>= 10000, including Dual Apps/Work Profile);
    # leave socketless kernel packets (ICMPv6 NDP, TCP FIN/RST) untouched
    "$tool" $IPT_WAIT -A "$CHAIN" -m owner --uid-owner 10000-999999999 -j REJECT >/dev/null 2>&1
    "$tool" $IPT_WAIT -I OUTPUT 1 -j "$CHAIN" >/dev/null 2>&1

    # Also block tethering / hotspot forwarding
    while "$tool" $IPT_WAIT -D FORWARD -j "$FWD_CHAIN" >/dev/null 2>&1; do :; done
    "$tool" $IPT_WAIT -F "$FWD_CHAIN" >/dev/null 2>&1
    "$tool" $IPT_WAIT -N "$FWD_CHAIN" >/dev/null 2>&1
    "$tool" $IPT_WAIT -A "$FWD_CHAIN" -j DROP >/dev/null 2>&1
    "$tool" $IPT_WAIT -I FORWARD 1 -j "$FWD_CHAIN" >/dev/null 2>&1
}

remove_net_lock_tool() {
    tool="$1"
    while "$tool" $IPT_WAIT -D OUTPUT -j "$CHAIN" >/dev/null 2>&1; do :; done
    "$tool" $IPT_WAIT -F "$CHAIN" >/dev/null 2>&1
    "$tool" $IPT_WAIT -X "$CHAIN" >/dev/null 2>&1

    while "$tool" $IPT_WAIT -D FORWARD -j "$FWD_CHAIN" >/dev/null 2>&1; do :; done
    "$tool" $IPT_WAIT -F "$FWD_CHAIN" >/dev/null 2>&1
    "$tool" $IPT_WAIT -X "$FWD_CHAIN" >/dev/null 2>&1
}

is_net_lock_top() {
    iptables $IPT_WAIT -L OUTPUT -n --line-numbers 2>/dev/null | head -n 4 | grep -q "^1[[:space:]].*$CHAIN"
}

apply_net_lock() {
    apply_net_lock_tool iptables
    apply_net_lock_tool ip6tables
    echo "1" > "$NET_ACTIVE_FILE"
}

remove_net_lock() {
    remove_net_lock_tool iptables
    remove_net_lock_tool ip6tables
    echo "0" > "$NET_ACTIVE_FILE"
}

sync_net_firewall() {
    desired=$(should_lock_net)
    if [ "$desired" = "1" ]; then
        if ! is_net_lock_top || [ "$(cat "$NET_ACTIVE_FILE" 2>/dev/null)" != "1" ]; then
            apply_net_lock
            log -t FamilyLockModule "Internet firewall LOCKED (only Family Link allowed)"
        fi
    else
        if [ "$(cat "$NET_ACTIVE_FILE" 2>/dev/null)" = "1" ] || iptables $IPT_WAIT -L "$CHAIN" -n >/dev/null 2>&1; then
            remove_net_lock
            log -t FamilyLockModule "Internet firewall UNLOCKED"
        fi
    fi
}
