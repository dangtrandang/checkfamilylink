#!/system/bin/sh
# Family Link Lock Cleanup - Local Usage Tracker & Bypass Cross-Referencer
# Tracks actual foreground (FG) and background media (MEDIA) seconds per app
# in memory and flushes to /data/adb/familylock_local_usage.txt every ~60s.

LT_USAGE_FILE="/data/adb/familylock_local_usage.txt"
LT_SESS_FILE="/data/adb/familylock_local_sessions.log"
LT_ENFORCE_FILE="/data/adb/familylock_local_enforce"
LT_RAM_DIR="/dev/fl_local_tracker"

LT_BUSYBOX="/data/adb/magisk/busybox"
if [ ! -x "$LT_BUSYBOX" ]; then
    LT_BUSYBOX="busybox"
fi

LT_DATE=""
LT_SCREEN_SEC=0
LT_FLUSH_TICK=0
LT_SESS_PKG=""
LT_SESS_TYPE=""
LT_SESS_START=""
LT_SESS_SEC=0

lt_init_ram() {
    mkdir -p "$LT_RAM_DIR" 2>/dev/null
    today=$(date +%Y-%m-%d)
    LT_DATE="$today"
    LT_SCREEN_SEC=0
    rm -f "$LT_RAM_DIR"/*.app 2>/dev/null

    if [ -f "$LT_USAGE_FILE" ]; then
        file_date=$(grep -m1 "^DATE|" "$LT_USAGE_FILE" 2>/dev/null | cut -d'|' -f2 | tr -d '\r\n ')
        if [ "$file_date" = "$today" ]; then
            scr=$(grep -m1 "^SCREEN|" "$LT_USAGE_FILE" 2>/dev/null | cut -d'|' -f2 | tr -d '\r\n ')
            [ -n "$scr" ] && LT_SCREEN_SEC=$((scr + 0))
            grep "^APP|" "$LT_USAGE_FILE" 2>/dev/null | while IFS='|' read -r _ pkg fg med; do
                pkg=$(echo "$pkg" | tr -d '\r\n ')
                [ -z "$pkg" ] && continue
                echo "$((fg + 0)) $((med + 0))" > "$LT_RAM_DIR/${pkg}.app"
            done
        else
            # New day: archive/reset
            : > "$LT_SESS_FILE"
        fi
    fi
}

lt_flush_disk() {
    [ -z "$LT_DATE" ] && return
    tmp="${LT_USAGE_FILE}.tmp"
    {
        echo "DATE|$LT_DATE"
        echo "SCREEN|$LT_SCREEN_SEC"
        for f in "$LT_RAM_DIR"/*.app; do
            [ -f "$f" ] || continue
            pkg=$(basename "$f" .app)
            read -r fg med < "$f" 2>/dev/null
            echo "APP|$pkg|$((fg + 0))|$((med + 0))"
        done
    } > "$tmp" 2>/dev/null
    mv "$tmp" "$LT_USAGE_FILE" 2>/dev/null
}

lt_add_sec() {
    pkg="$1"
    kind="$2"
    sec="$3"
    [ -z "$pkg" ] && return
    f="$LT_RAM_DIR/${pkg}.app"
    fg=0
    med=0
    if [ -f "$f" ]; then
        read -r fg med < "$f" 2>/dev/null
        fg=$((fg + 0))
        med=$((med + 0))
    fi
    if [ "$kind" = "FG" ]; then
        fg=$((fg + sec))
    else
        med=$((med + sec))
    fi
    echo "$fg $med" > "$f"
}

lt_get_total_min() {
    pkg="$1"
    f="$LT_RAM_DIR/${pkg}.app"
    if [ -f "$f" ]; then
        read -r fg med < "$f" 2>/dev/null
        echo $(( (fg + med) / 60 ))
    else
        echo 0
    fi
}

lt_close_session() {
    end_hms="$1"
    if [ -n "$LT_SESS_PKG" ] && [ "$LT_SESS_SEC" -ge 10 ]; then
        echo "${LT_SESS_START}|${end_hms}|${LT_SESS_PKG}|${LT_SESS_TYPE}|${LT_SESS_SEC}" >> "$LT_SESS_FILE"
        # Keep session log bounded to last 200 lines
        if [ -f "$LT_SESS_FILE" ]; then
            lines=$(wc -l < "$LT_SESS_FILE" 2>/dev/null)
            if [ "${lines:-0}" -gt 220 ]; then
                tail -n 180 "$LT_SESS_FILE" > "${LT_SESS_FILE}.tmp" 2>/dev/null && mv "${LT_SESS_FILE}.tmp" "$LT_SESS_FILE"
            fi
        fi
    fi
    LT_SESS_PKG=""
    LT_SESS_TYPE=""
    LT_SESS_START=""
    LT_SESS_SEC=0
}

lt_track_tick() {
    fg_all="$1"
    is_screen_off="$2"
    is_fl_locked="$3"
    step_sec="${4:-5}"

    today=$(date +%Y-%m-%d)
    now_hms=$(date +%H:%M:%S)

    if [ "$LT_DATE" != "$today" ]; then
        lt_close_session "$now_hms"
        lt_init_ram
    fi

    cur_fg=""
    if [ "$is_screen_off" = false ] && [ "$is_fl_locked" = false ]; then
        LT_SCREEN_SEC=$((LT_SCREEN_SEC + step_sec))
        cur_fg=$(echo "$fg_all" | grep -oE '[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)+/' | head -n1 | tr -d '/')
        case "$cur_fg" in
            com.miui.home|com.android.systemui|com.google.android.apps.kids.familylinkhelper|"")
                cur_fg=""
                ;;
        esac
        if [ -n "$cur_fg" ]; then
            lt_add_sec "$cur_fg" "FG" "$step_sec"
        fi
    fi

    # Detect active playing media sessions (state=3 -> STATE_PLAYING)
    active_media_pkgs=$(dumpsys media_session </dev/null 2>/dev/null | $LT_BUSYBOX awk '
        /package=/ {
            if (match($0, /package=[a-zA-Z0-9._]+/)) {
                pkg = substr($0, RSTART+8, RLENGTH-8)
            }
        }
        /state=PlaybackState \{state=3/ {
            if (pkg != "") print pkg
        }
    ' | sort -u)

    cur_bg_media=""
    for mpkg in $active_media_pkgs; do
        [ -z "$mpkg" ] && continue
        [ "$mpkg" = "$cur_fg" ] && continue
        case "$mpkg" in
            com.android.*|com.google.android.gms) continue ;;
        esac
        lt_add_sec "$mpkg" "MEDIA" "$step_sec"
        [ -z "$cur_bg_media" ] && cur_bg_media="$mpkg"
    done

    # Update session timeline (prioritize active FG app, else active BG media)
    sess_pkg=""
    sess_type=""
    if [ -n "$cur_fg" ]; then
        sess_pkg="$cur_fg"
        sess_type="FG"
    elif [ -n "$cur_bg_media" ]; then
        sess_pkg="$cur_bg_media"
        sess_type="MEDIA"
    fi

    if [ "$sess_pkg" = "$LT_SESS_PKG" ] && [ "$sess_type" = "$LT_SESS_TYPE" ]; then
        if [ -n "$sess_pkg" ]; then
            LT_SESS_SEC=$((LT_SESS_SEC + step_sec))
        fi
    else
        lt_close_session "$now_hms"
        if [ -n "$sess_pkg" ]; then
            LT_SESS_PKG="$sess_pkg"
            LT_SESS_TYPE="$sess_type"
            LT_SESS_START="$now_hms"
            LT_SESS_SEC="$step_sec"
        fi
    fi

    # Optional Mức 2: Hard-lock app if Local Total >= Family Link Setup Limit
    if [ -f "$LT_ENFORCE_FILE" ] && [ "$(cat "$LT_ENFORCE_FILE" 2>/dev/null | tr -d '\r\n ')" = "1" ]; then
        if [ -f "/data/adb/familylock_policy_current.txt" ]; then
            for chk_pkg in $cur_fg $active_media_pkgs; do
                [ -z "$chk_pkg" ] && continue
                lim_min=$(grep "^LIMIT|${chk_pkg}|" /data/adb/familylock_policy_current.txt 2>/dev/null | cut -d'|' -f3 | tr -d '\r\n ')
                if [ -n "$lim_min" ] && [ "$lim_min" -gt 0 ] 2>/dev/null; then
                    loc_min=$(lt_get_total_min "$chk_pkg")
                    if [ "$loc_min" -ge "$lim_min" ]; then
                        log -t "FamilyLockModule" "Local Limit Enforcer: $chk_pkg reached ${loc_min}m >= ${lim_min}m limit, force-stopping"
                        am force-stop "$chk_pkg" </dev/null >/dev/null 2>&1
                    fi
                fi
            done
        fi
    fi

    LT_FLUSH_TICK=$((LT_FLUSH_TICK + 1))
    if [ "$LT_FLUSH_TICK" -ge 12 ]; then
        LT_FLUSH_TICK=0
        lt_flush_disk
    fi
}
