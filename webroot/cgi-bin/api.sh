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
TIMEOUT_PARAM=$(echo "$QUERY_STRING" | grep -oE "timeout=[0-9]+" | cut -d= -f2)
REFRESH_PARAM=$(echo "$QUERY_STRING" | grep -oE "refresh=[01]" | cut -d= -f2)
ENABLED_PARAM=$(echo "$QUERY_STRING" | grep -oE "enabled=[01]" | cut -d= -f2)

urldecode() {
    local bb="/data/adb/magisk/busybox"
    [ ! -x "$bb" ] && bb="busybox"
    printf '%s' "$1" | $bb awk '
    BEGIN {
        for (i = 0; i < 256; i++) ord[sprintf("%02X", i)] = sprintf("%c", i)
    }
    {
        gsub(/\+/, " ")
        out = ""
        n = length($0)
        for (i = 1; i <= n; i++) {
            c = substr($0, i, 1)
            if (c == "%" && i + 2 <= n) {
                hex = toupper(substr($0, i + 1, 2))
                if (hex in ord) { out = out ord[hex]; i += 2; continue }
            }
            out = out c
        }
        printf "%s", out
    }'
}

RAW_URL_PARAM=$(echo "$QUERY_STRING" | tr '&' '\n' | grep '^url=' | head -n 1 | cut -d= -f2-)
URL_PARAM=$(urldecode "$RAW_URL_PARAM")
RAW_EMAIL_PARAM=$(echo "$QUERY_STRING" | tr '&' '\n' | grep '^email=' | head -n 1 | cut -d= -f2-)
EMAIL_PARAM=$(urldecode "$RAW_EMAIL_PARAM")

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
BG_BLOCK_FILE="/data/adb/familylock_bg_block.txt"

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

is_bg_blocked() {
    if [ -f "$BG_BLOCK_FILE" ]; then
        if grep -q "^$1$" "$BG_BLOCK_FILE"; then
            return 0
        fi
    fi
    return 1
}

# Ensure whitelist files exist
touch "$WHITELIST_FILE"
touch "$NET_WHITELIST_FILE"
if [ ! -f "$BG_BLOCK_FILE" ]; then
    echo "com.spotify.music" > "$BG_BLOCK_FILE"
fi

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

        if is_bg_blocked "$pkg"; then
            bg_blocked="true"
        else
            bg_blocked="false"
        fi

        echo "    { \"package\": \"$pkg\", \"has_overlay\": $has_overlay, \"whitelisted\": $whitelisted, \"enabled\": $enabled, \"net_whitelisted\": $net_whitelisted, \"bg_blocked\": $bg_blocked }"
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
elif [ "$ACTION" = "bg_toggle" ] && [ -n "$PACKAGE" ]; then
    if grep -q "^$PACKAGE$" "$BG_BLOCK_FILE" 2>/dev/null; then
        grep -v "^$PACKAGE$" "$BG_BLOCK_FILE" > "${BG_BLOCK_FILE}.tmp"
        mv "${BG_BLOCK_FILE}.tmp" "$BG_BLOCK_FILE"
        status="removed"
        appops set "$PACKAGE" RUN_ANY_IN_BACKGROUND default >/dev/null 2>&1
        appops set "$PACKAGE" RUN_IN_BACKGROUND default >/dev/null 2>&1
        appops set "$PACKAGE" START_FOREGROUND default >/dev/null 2>&1
    else
        echo "$PACKAGE" >> "$BG_BLOCK_FILE"
        status="added"
        appops set "$PACKAGE" RUN_ANY_IN_BACKGROUND ignore >/dev/null 2>&1
        appops set "$PACKAGE" RUN_IN_BACKGROUND ignore >/dev/null 2>&1
        appops set "$PACKAGE" START_FOREGROUND ignore >/dev/null 2>&1
        am force-stop "$PACKAGE" >/dev/null 2>&1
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
elif [ "$ACTION" = "fl_status" ]; then
    if [ -f "$MODDIR/fl_monitor.sh" ]; then
        . "$MODDIR/fl_monitor.sh"
        if [ "$REFRESH_PARAM" = "1" ] || [ ! -f "$FL_CUR_FILE" ]; then
            scan_familylink_policy force >/dev/null 2>&1
        fi
        read_webhook_conf
        last_scan=""
        [ -f "$FL_LAST_SCAN_FILE" ] && last_scan=$(cat "$FL_LAST_SCAN_FILE" 2>/dev/null | tr -d '\r\n')
        esc_url=$(json_escape "$WEBHOOK_URL")
        esc_email=$(json_escape "$EMAIL_TO")
        esc_scan=$(json_escape "$last_scan")

        [ ! -f "$FL_CUR_FILE" ] && touch "$FL_CUR_FILE"
        [ ! -f "$FL_PREV_FILE" ] && touch "$FL_PREV_FILE"
        [ ! -f "$FL_USAGE_FILE" ] && touch "$FL_USAGE_FILE"
        [ ! -f "$FL_LABELS_FILE" ] && touch "$FL_LABELS_FILE"
        [ ! -f "$FL_HIST_FILE" ] && touch "$FL_HIST_FILE"

        LT_USAGE_FILE="/data/adb/familylock_local_usage.txt"
        LT_SESS_FILE="/data/adb/familylock_local_sessions.log"
        LT_ENFORCE_FILE="/data/adb/familylock_local_enforce"
        [ ! -f "$LT_USAGE_FILE" ] && touch "$LT_USAGE_FILE"
        [ ! -f "$LT_SESS_FILE" ] && touch "$LT_SESS_FILE"
        local_enforce=$(cat "$LT_ENFORCE_FILE" 2>/dev/null | tr -d '\r\n ')
        [ "$local_enforce" != "1" ] && local_enforce="0"
        today_str=$(date +%Y-%m-%d)

        $FL_BUSYBOX awk -F'|' \
            -v url="$esc_url" \
            -v email="$esc_email" \
            -v mon="$MONITOR_ENABLED" \
            -v lscan="$esc_scan" \
            -v lenf="$local_enforce" \
            -v today="$today_str" '
        function jesc(s) {
            gsub(/\\/, "\\\\", s)
            gsub(/"/, "\\\"", s)
            gsub(/\r/, "", s)
            gsub(/\n/, " ", s)
            return s
        }
        ARGIND == 1 {
            if ($1 == "LIMIT") prev_lim[$2] = $3
            next
        }
        ARGIND == 2 {
            if ($1 == "DATE") fl_u_date = $2
            else if ($1 == "USAGE" && (fl_u_date == "" || fl_u_date == today)) usage[$2] = $3
            next
        }
        ARGIND == 3 {
            if ($1 == "LIMIT") {
                lim_n++
                lim_pkg[lim_n] = $2
                lim_min[lim_n] = $3
            } else if ($1 == "ALWAYS") {
                alw_n++
                alw_pkg[alw_n] = $2
            } else if ($1 == "SCREEN") {
                scr_n++
                scr_day[scr_n] = $2
                scr_en[scr_n] = $3
                scr_min[scr_n] = $4
            }
            next
        }
        ARGIND == 4 {
            if (NF >= 5) {
                h_n++
                h_t[h_n] = $1; h_ty[h_n] = $2; h_tg[h_n] = $3; h_o[h_n] = $4; h_nw[h_n] = $5
            }
            next
        }
        ARGIND == 5 {
            if ($1 == "LABEL" && $2 != "" && $3 != "") {
                lbl_n++
                lbl_pkg[lbl_n] = $2
                lbl_val[lbl_n] = $3
            }
            next
        }
        ARGIND == 6 {
            if ($1 == "DATE") {
                lt_date = $2
            } else if ($1 == "SCREEN" && lt_date == today) {
                lt_scr_sec = $2 + 0
            } else if ($1 == "APP" && lt_date == today && $2 != "") {
                lt_fg[$2] = $3 + 0
                lt_med[$2] = $4 + 0
                lt_n++
                lt_pkgs[lt_n] = $2
            }
            next
        }
        ARGIND == 7 {
            if (NF >= 5) {
                ls_n++
                ls_st[ls_n] = $1; ls_en[ls_n] = $2; ls_pkg[ls_n] = $3; ls_ty[ls_n] = $4; ls_sec[ls_n] = $5 + 0; ls_act[ls_n] = (NF >= 6 ? $6 : "")
            }
            next
        }
        END {
            printf "{\n"
            printf "  \"status\": \"success\",\n"
            printf "  \"webhook_url\": \"%s\",\n", url
            printf "  \"email_to\": \"%s\",\n", email
            printf "  \"monitor_enabled\": %s,\n", (mon == "1" ? "true" : "false")
            printf "  \"last_scan\": \"%s\",\n", lscan
            printf "  \"local_screen_sec\": %d,\n", lt_scr_sec + 0
            printf "  \"local_enforce\": %s,\n", (lenf == "1" ? "true" : "false")

            printf "  \"limits\": ["
            for (i = 1; i <= lim_n; i++) {
                p = lim_pkg[i]
                pm = (p in prev_lim) ? prev_lim[p] : "-1"
                ut = (p in usage) ? usage[p] : "0"
                lfg = (p in lt_fg) ? lt_fg[p] : 0
                lmed = (p in lt_med) ? lt_med[p] : 0
                if (i > 1) printf ","
                printf "{\"package\":\"%s\",\"minutes\":%d,\"prev_minutes\":%d,\"used_today\":%d,\"local_fg_sec\":%d,\"local_media_sec\":%d}", jesc(p), lim_min[i]+0, pm+0, ut+0, lfg, lmed
            }
            printf "],\n"

            printf "  \"always_allowed\": ["
            for (i = 1; i <= alw_n; i++) {
                if (i > 1) printf ","
                printf "\"%s\"", jesc(alw_pkg[i])
            }
            printf "],\n"

            printf "  \"screen_time\": ["
            for (i = 1; i <= scr_n; i++) {
                if (i > 1) printf ","
                printf "{\"day\":%d,\"enabled\":%s,\"minutes\":%d}", scr_day[i]+0, (scr_en[i]=="1" ? "true" : "false"), scr_min[i]+0
            }
            printf "],\n"

            printf "  \"labels\": {"
            for (i = 1; i <= lbl_n; i++) {
                if (i > 1) printf ","
                printf "\"%s\":\"%s\"", jesc(lbl_pkg[i]), jesc(lbl_val[i])
            }
            printf "},\n"

            printf "  \"local_apps\": ["
            for (i = 1; i <= lt_n; i++) {
                p = lt_pkgs[i]
                ut = (p in usage) ? usage[p] : 0
                if (i > 1) printf ","
                printf "{\"package\":\"%s\",\"fg_sec\":%d,\"media_sec\":%d,\"fl_used\":%d}", jesc(p), lt_fg[p], lt_med[p], ut+0
            }
            printf "],\n"

            printf "  \"local_sessions\": ["
            lsc = 0
            for (i = ls_n; i >= 1 && lsc < 40; i--) {
                if (lsc > 0) printf ","
                printf "{\"start\":\"%s\",\"end\":\"%s\",\"package\":\"%s\",\"type\":\"%s\",\"sec\":%d,\"activity\":\"%s\"}", jesc(ls_st[i]), jesc(ls_en[i]), jesc(ls_pkg[i]), jesc(ls_ty[i]), ls_sec[i], jesc(ls_act[i])
                lsc++
            }
            printf "],\n"

            printf "  \"history\": ["
            cnt = 0
            for (i = h_n; i >= 1 && cnt < 50; i--) {
                if (cnt > 0) printf ","
                printf "{\"time\":\"%s\",\"type\":\"%s\",\"target\":\"%s\",\"old_val\":\"%s\",\"new_val\":\"%s\"}", jesc(h_t[i]), jesc(h_ty[i]), jesc(h_tg[i]), jesc(h_o[i]), jesc(h_nw[i])
                cnt++
            }
            printf "]\n"
            printf "}\n"
        }' "$FL_PREV_FILE" "$FL_USAGE_FILE" "$FL_CUR_FILE" "$FL_HIST_FILE" "$FL_LABELS_FILE" "$LT_USAGE_FILE" "$LT_SESS_FILE"
    else
        echo "{ \"status\": \"error\", \"message\": \"fl_monitor.sh not found\" }"
    fi
elif [ "$ACTION" = "fl_webhook_set" ]; then
    if [ -f "$MODDIR/fl_monitor.sh" ]; then
        . "$MODDIR/fl_monitor.sh"
        read_webhook_conf
        [ -n "$RAW_URL_PARAM" ] && WEBHOOK_URL="$URL_PARAM"
        [ -n "$EMAIL_PARAM" ] && EMAIL_TO="$EMAIL_PARAM"
        if [ "$ENABLED_PARAM" = "0" ] || [ "$ENABLED_PARAM" = "1" ]; then
            MONITOR_ENABLED="$ENABLED_PARAM"
        fi
        cat <<EOF > "$FL_WEBHOOK_CONF"
WEBHOOK_URL=$WEBHOOK_URL
WEBHOOK_KEY=$WEBHOOK_KEY
EMAIL_TO=$EMAIL_TO
MONITOR_ENABLED=$MONITOR_ENABLED
EOF
        esc_url=$(json_escape "$WEBHOOK_URL")
        esc_email=$(json_escape "$EMAIL_TO")
        echo "{ \"status\": \"success\", \"webhook_url\": \"$esc_url\", \"email_to\": \"$esc_email\", \"monitor_enabled\": $([ "$MONITOR_ENABLED" = "1" ] && echo "true" || echo "false") }"
    else
        echo "{ \"status\": \"error\", \"message\": \"fl_monitor.sh not found\" }"
    fi
elif [ "$ACTION" = "fl_webhook_test" ]; then
    if [ -f "$MODDIR/fl_monitor.sh" ]; then
        . "$MODDIR/fl_monitor.sh"
        read_webhook_conf
        if [ -z "$WEBHOOK_URL" ]; then
            echo "{ \"status\": \"error\", \"message\": \"Chua cau hinh Webhook URL\" }"
        else
            now_ts=$(date '+%Y-%m-%d %H:%M:%S')
            resp=$(send_gmail_alert "[Test Family Link Monitor] Ket noi thanh cong ($now_ts)" "Email thu nghiem gui tu Web Panel module familylink-cleanup luc $now_ts.\n- [THEM GIOI HAN] com.zing.zalo: Khong gioi han -> 15p (Mau hien thi)")
            esc_resp=$(json_escape "$resp")
            if echo "$resp" | grep -qi "ok"; then
                echo "{ \"status\": \"success\", \"message\": \"Da gui email test thanh cong\", \"response\": \"$esc_resp\" }"
            else
                echo "{ \"status\": \"error\", \"message\": \"Webhook phan hoi loi: $esc_resp\" }"
            fi
        fi
    else
        echo "{ \"status\": \"error\", \"message\": \"fl_monitor.sh not found\" }"
    fi
elif [ "$ACTION" = "fl_history_clear" ]; then
    if [ -f "$MODDIR/fl_monitor.sh" ]; then
        . "$MODDIR/fl_monitor.sh"
        : > "$FL_HIST_FILE"
        echo "{ \"status\": \"success\", \"message\": \"Da xoa lich su thay doi\" }"
    else
        echo "{ \"status\": \"error\", \"message\": \"fl_monitor.sh not found\" }"
    fi
elif [ "$ACTION" = "local_enforce_toggle" ]; then
    LT_ENFORCE_FILE="/data/adb/familylock_local_enforce"
    cur=$(cat "$LT_ENFORCE_FILE" 2>/dev/null | tr -d '\r\n ')
    if [ "$cur" = "1" ]; then
        echo "0" > "$LT_ENFORCE_FILE"
        echo "{ \"status\": \"success\", \"local_enforce\": false }"
    else
        echo "1" > "$LT_ENFORCE_FILE"
        echo "{ \"status\": \"success\", \"local_enforce\": true }"
    fi
elif [ "$ACTION" = "local_usage_clear" ]; then
    : > /data/adb/familylock_local_usage.txt
    : > /data/adb/familylock_local_sessions.log
    rm -f /dev/fl_local_tracker/*.app 2>/dev/null
    touch /data/adb/familylock_local_reset
    echo "{ \"status\": \"success\", \"message\": \"Da xoa log local hom nay\" }"
elif [ "$ACTION" = "screen_timeout_status" ]; then
    ST_FILE="/data/adb/familylock_screen_timeout"
    [ ! -f "$ST_FILE" ] && echo "120000" > "$ST_FILE"
    target_to=$(cat "$ST_FILE" 2>/dev/null | tr -d '\r\n ')
    [ -z "$target_to" ] && target_to="120000"
    cur_to=$(settings get system screen_off_timeout 2>/dev/null | tr -d '\r\n ')
    echo "{ \"status\": \"success\", \"timeout_ms\": $((target_to + 0)), \"current_ms\": $((cur_to + 0)) }"
elif [ "$ACTION" = "screen_timeout_set" ]; then
    ST_FILE="/data/adb/familylock_screen_timeout"
    case "$TIMEOUT_PARAM" in
        0|60000|120000|300000|900000|1800000)
            echo "$TIMEOUT_PARAM" > "$ST_FILE"
            if [ "$TIMEOUT_PARAM" -gt 0 ]; then
                settings put system screen_off_timeout "$TIMEOUT_PARAM" >/dev/null 2>&1
                settings put global stay_on_while_plugged_in 0 >/dev/null 2>&1
            fi
            echo "{ \"status\": \"success\", \"timeout_ms\": $((TIMEOUT_PARAM + 0)) }"
            ;;
        *)
            echo "{ \"status\": \"error\", \"message\": \"Invalid timeout value\" }"
            ;;
    esac
else
    echo "{ \"status\": \"error\", \"message\": \"Invalid action or missing parameters\" }"
fi
