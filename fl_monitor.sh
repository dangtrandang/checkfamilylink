#!/system/bin/sh
# Family Link Policy Monitor & Gmail Webhook Notifier
# Monitors /data/data/com.google.android.gms/databases/kids_supervision for changes
# in App Time Limits (type=30), Always Allowed (type=32), and Daily Screen Time.

MODDIR_MON="/data/adb/modules/familylink-cleanup"
if [ ! -f "$MODDIR_MON/fl_reader.dex" ]; then
    MODDIR_MON=$(dirname "$0")
fi

FL_BUSYBOX="/data/adb/magisk/busybox"
if [ ! -x "$FL_BUSYBOX" ]; then
    FL_BUSYBOX="busybox"
fi

FL_DB="/data/data/com.google.android.gms/databases/kids_supervision"
FL_DB_WAL="${FL_DB}-wal"
FL_DB_SHM="${FL_DB}-shm"

FL_WEBHOOK_CONF="/data/adb/familylock_webhook.conf"
FL_CUR_FILE="/data/adb/familylock_policy_current.txt"
FL_PREV_FILE="/data/adb/familylock_policy_prev.txt"
FL_USAGE_FILE="/data/adb/familylock_policy_usage.txt"
FL_LABELS_FILE="/data/adb/familylock_app_labels.txt"
FL_HIST_FILE="/data/adb/familylock_policy_history.log"
FL_SIG_FILE="/data/adb/familylock_db_sig"
FL_LAST_SCAN_FILE="/data/adb/familylock_last_scan"

read_webhook_conf() {
    WEBHOOK_URL="https://script.google.com/macros/s/AKfycbw3hY87WP09EMbpatF0Tr-udqWzAz3DQnY--kmyom0AVjgZvZWgCeoSLaLEsYIL2Ng/exec"
    WEBHOOK_KEY="meocon0301"
    EMAIL_TO="dangtrandang@gmail.com"
    MONITOR_ENABLED="1"

    if [ ! -f "$FL_WEBHOOK_CONF" ]; then
        cat <<'EOF' > "$FL_WEBHOOK_CONF"
WEBHOOK_URL=https://script.google.com/macros/s/AKfycbw3hY87WP09EMbpatF0Tr-udqWzAz3DQnY--kmyom0AVjgZvZWgCeoSLaLEsYIL2Ng/exec
WEBHOOK_KEY=meocon0301
EMAIL_TO=dangtrandang@gmail.com
MONITOR_ENABLED=1
EOF
    fi

    if [ -f "$FL_WEBHOOK_CONF" ]; then
        while IFS='=' read -r k v; do
            k=$(echo "$k" | tr -d '\r\n ')
            v=$(echo "$v" | tr -d '\r\n')
            case "$k" in
                WEBHOOK_URL) WEBHOOK_URL="$v" ;;
                WEBHOOK_KEY) [ -n "$v" ] && WEBHOOK_KEY="$v" ;;
                EMAIL_TO) [ -n "$v" ] && EMAIL_TO="$v" ;;
                MONITOR_ENABLED) [ -n "$v" ] && MONITOR_ENABLED="$v" ;;
            esac
        done < "$FL_WEBHOOK_CONF"
    fi
}

json_escape() {
    printf '%s' "$1" | $FL_BUSYBOX awk '
    BEGIN { ORS="" }
    {
        gsub(/\\/, "\\\\")
        gsub(/"/, "\\\"")
        gsub(/\r/, "")
        if (NR > 1) printf "\\n"
        printf "%s", $0
    }'
}

send_gmail_alert() {
    local subj="$1"
    local body="$2"
    local device_name
    device_name=$(getprop ro.product.model 2>/dev/null)
    [ -z "$device_name" ] && device_name="Android"

    read_webhook_conf
    if [ -z "$WEBHOOK_URL" ]; then
        return 1
    fi

    local esc_key esc_to esc_subj esc_body esc_dev labels_json payload resp
    esc_key=$(json_escape "$WEBHOOK_KEY")
    esc_to=$(json_escape "$EMAIL_TO")
    esc_subj=$(json_escape "$subj")
    esc_body=$(json_escape "$body")
    esc_dev=$(json_escape "$device_name")

    labels_json="{}"
    if [ -f "$FL_LABELS_FILE" ]; then
        labels_json=$($FL_BUSYBOX awk -F'|' '
        function jesc(s) {
            gsub(/\\/, "\\\\", s)
            gsub(/"/, "\\\"", s)
            gsub(/\r/, "", s)
            gsub(/\n/, " ", s)
            return s
        }
        BEGIN { printf "{" }
        $1 == "LABEL" && $2 != "" && $3 != "" {
            if (cnt > 0) printf ","
            printf "\"%s\":\"%s\"", jesc($2), jesc($3)
            cnt++
        }
        END { printf "}" }' "$FL_LABELS_FILE")
    fi

    payload="{\"key\":\"${esc_key}\",\"to\":\"${esc_to}\",\"device\":\"${esc_dev}\",\"subject\":\"${esc_subj}\",\"body\":\"${esc_body}\",\"labels\":${labels_json}}"

    resp=$(/system/bin/curl -sS -L --max-time 20 \
        -H "Content-Type: application/json" \
        --data "$payload" \
        "$WEBHOOK_URL" 2>&1)
    echo "$resp"
}

day_label() {
    case "$1" in
        1) echo "Thứ 2" ;;
        2) echo "Thứ 3" ;;
        3) echo "Thứ 4" ;;
        4) echo "Thứ 5" ;;
        5) echo "Thứ 6" ;;
        6) echo "Thứ 7" ;;
        7) echo "Chủ nhật" ;;
        *) echo "Ngày $1" ;;
    esac
}

scan_familylink_policy() {
    local force="$1"
    [ ! -f "$FL_DB" ] && return 1
    [ ! -f "$MODDIR_MON/fl_reader.dex" ] && return 1

    # Quick signature check to avoid unnecessary reads
    local s1 s2 cur_sig old_sig
    s1=$($FL_BUSYBOX stat -c '%Y:%s' "$FL_DB" 2>/dev/null)
    s2=""
    [ -f "$FL_DB_WAL" ] && s2=$($FL_BUSYBOX stat -c '%Y:%s' "$FL_DB_WAL" 2>/dev/null)
    cur_sig="${s1}|${s2}"

    local today_mon last_scan_date
    today_mon=$(date +%Y-%m-%d)
    last_scan_date=""
    [ -f "$FL_LAST_SCAN_FILE" ] && last_scan_date=$(cut -c1-10 "$FL_LAST_SCAN_FILE" 2>/dev/null)

    if [ "$force" != "force" ] && [ -f "$FL_SIG_FILE" ] && [ -f "$FL_CUR_FILE" ] && [ "$last_scan_date" = "$today_mon" ]; then
        old_sig=$(cat "$FL_SIG_FILE" 2>/dev/null)
        if [ "$cur_sig" = "$old_sig" ]; then
            return 0
        fi
    fi

    # Copy DB + WAL to temp location so we never lock GMS database
    local tmp_base="/data/local/tmp/fl_mon_ks_$$"
    cp "$FL_DB" "${tmp_base}.db" 2>/dev/null || return 1
    [ -f "$FL_DB_WAL" ] && cp "$FL_DB_WAL" "${tmp_base}.db-wal" 2>/dev/null
    [ -f "$FL_DB_SHM" ] && cp "$FL_DB_SHM" "${tmp_base}.db-shm" 2>/dev/null

    local raw_out="${tmp_base}.out"
    CLASSPATH="$MODDIR_MON/fl_reader.dex" app_process / FlReader "${tmp_base}.db" > "$raw_out" 2>/dev/null
    local rc=$?
    rm -f "${tmp_base}.db" "${tmp_base}.db-wal" "${tmp_base}.db-shm"

    if [ "$rc" -ne 0 ] || [ ! -s "$raw_out" ]; then
        rm -f "$raw_out"
        return 1
    fi

    local new_policy="${tmp_base}.pol"
    local new_usage="${tmp_base}.usg"
    local new_labels="${tmp_base}.lbl"
    grep -E '^(LIMIT|ALWAYS|SCREEN)\|' "$raw_out" | sort > "$new_policy"
    {
        echo "DATE|${today_mon}"
        grep '^USAGE|' "$raw_out"
    } > "$new_usage"
    grep '^LABEL|' "$raw_out" > "$new_labels"
    rm -f "$raw_out"

    # Update usage, labels, and scan metadata
    mv "$new_usage" "$FL_USAGE_FILE"
    mv "$new_labels" "$FL_LABELS_FILE"
    echo "$cur_sig" > "$FL_SIG_FILE"
    date '+%Y-%m-%d %H:%M:%S' > "$FL_LAST_SCAN_FILE"

    # First run: save baseline without sending alert
    if [ ! -f "$FL_CUR_FILE" ]; then
        mv "$new_policy" "$FL_CUR_FILE"
        cp "$FL_CUR_FILE" "$FL_PREV_FILE"
        touch "$FL_HIST_FILE"
        return 0
    fi

    # Compare policy snapshot
    if cmp -s "$FL_CUR_FILE" "$new_policy"; then
        rm -f "$new_policy"
        return 0
    fi

    # Policy changed! Compute human-readable diff using busybox awk
    local now_ts diff_file
    now_ts=$(date '+%Y-%m-%d %H:%M:%S')
    diff_file="${tmp_base}.diff"

    $FL_BUSYBOX awk -F'|' -v ts="$now_ts" '
    function dname(d) {
        if (d==1) return "Thu 2"
        if (d==2) return "Thu 3"
        if (d==3) return "Thu 4"
        if (d==4) return "Thu 5"
        if (d==5) return "Thu 6"
        if (d==6) return "Thu 7"
        if (d==7) return "Chu nhat"
        return "Ngay " d
    }
    FNR == NR {
        if ($1 == "LIMIT") old_lim[$2] = $3
        else if ($1 == "ALWAYS") old_alw[$2] = 1
        else if ($1 == "SCREEN") old_scr[$2] = ($3 == "1" ? $4 "p" : "Tat")
        next
    }
    {
        if ($1 == "LIMIT") new_lim[$2] = $3
        else if ($1 == "ALWAYS") new_alw[$2] = 1
        else if ($1 == "SCREEN") new_scr[$2] = ($3 == "1" ? $4 "p" : "Tat")
    }
    END {
        # Check removed or modified app limits
        for (p in old_lim) {
            if (!(p in new_lim)) {
                printf "%s|LIMIT_REMOVED|%s|%sp|Khong gioi han\n", ts, p, old_lim[p]
            } else if (old_lim[p] != new_lim[p]) {
                printf "%s|LIMIT_CHANGED|%s|%sp|%sp\n", ts, p, old_lim[p], new_lim[p]
            }
        }
        # Check newly added app limits
        for (p in new_lim) {
            if (!(p in old_lim)) {
                printf "%s|LIMIT_ADDED|%s|Khong gioi han|%sp\n", ts, p, new_lim[p]
            }
        }
        # Check Always Allowed changes
        for (p in new_alw) {
            if (!(p in old_alw)) {
                printf "%s|ALWAYS_ADDED|%s|Binh thuong|Luon cho phep\n", ts, p
            }
        }
        for (p in old_alw) {
            if (!(p in new_alw)) {
                printf "%s|ALWAYS_REMOVED|%s|Luon cho phep|Binh thuong\n", ts, p
            }
        }
        # Check Daily Screen Time changes
        for (d in new_scr) {
            if ((d in old_scr) && old_scr[d] != new_scr[d]) {
                printf "%s|SCREEN_CHANGED|%s|%s|%s\n", ts, dname(d), old_scr[d], new_scr[d]
            }
        }
    }' "$FL_CUR_FILE" "$new_policy" | sort > "$diff_file"

    # Rotate snapshots
    cp "$FL_CUR_FILE" "$FL_PREV_FILE"
    mv "$new_policy" "$FL_CUR_FILE"

    if [ -s "$diff_file" ]; then
        # Append to history log and keep last 200 entries
        cat "$diff_file" >> "$FL_HIST_FILE"
        tail -n 200 "$FL_HIST_FILE" > "${FL_HIST_FILE}.tmp" && mv "${FL_HIST_FILE}.tmp" "$FL_HIST_FILE"

        read_webhook_conf
        if [ "$MONITOR_ENABLED" = "1" ] && [ -n "$WEBHOOK_URL" ]; then
            local msg_lines=""
            while IFS='|' read -r h_ts h_type h_tgt h_old h_new; do
                case "$h_type" in
                    LIMIT_REMOVED)  msg_lines="${msg_lines}\n- [GO GIOI HAN] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                    LIMIT_CHANGED)  msg_lines="${msg_lines}\n- [DOI GIOI HAN] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                    LIMIT_ADDED)    msg_lines="${msg_lines}\n- [THEM GIOI HAN] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                    ALWAYS_ADDED)   msg_lines="${msg_lines}\n- [LUON CHO PHEP] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                    ALWAYS_REMOVED) msg_lines="${msg_lines}\n- [BO LUON CHO PHEP] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                    SCREEN_CHANGED) msg_lines="${msg_lines}\n- [TONG GIO/NGAY] ${h_tgt}: ${h_old} -> ${h_new}" ;;
                esac
            done < "$diff_file"

            local body
            body=$(printf "Phat hien thay doi cau hinh Family Link luc %s:%b\n\nMo Web Panel (port 8080) de xem chi tiet lich su cu/moi." "$now_ts" "$msg_lines")
            log -t "FamilyLockModule" "Family Link policy changed, sending Gmail alert..."
            send_gmail_alert "[Canh bao Family Link] Thay doi gioi han app luc $now_ts" "$body" >/dev/null 2>&1 &
        fi
    fi

    rm -f "$diff_file"
    return 0
}
