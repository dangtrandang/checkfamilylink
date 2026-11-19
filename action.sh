#!/system/bin/sh
# Magisk Module Action Button Handler
# Ensures Web UI server is running and opens http://127.0.0.1:8080/

MODDIR="/data/adb/modules/familylink-cleanup"
[ ! -d "$MODDIR" ] && MODDIR=$(dirname "$0")

BUSYBOX="/data/adb/magisk/busybox"
[ ! -f "$BUSYBOX" ] && BUSYBOX="busybox"

# Ensure httpd is listening on 8080
if ! $BUSYBOX netstat -tuln 2>/dev/null | grep -q ":8080 "; then
    chmod -R 755 "$MODDIR/webroot" >/dev/null 2>&1
    $BUSYBOX httpd -p 8080 -h "$MODDIR/webroot" >/dev/null 2>&1
fi

echo "Opening Family Lock Web UI: http://127.0.0.1:8080/"
URL="http://127.0.0.1:8080/?t=$(date +%s)"
if pm path com.android.chrome >/dev/null 2>&1; then
    am start -a android.intent.action.VIEW -p com.android.chrome -d "$URL" >/dev/null 2>&1
elif pm path com.chrome.beta >/dev/null 2>&1; then
    am start -a android.intent.action.VIEW -p com.chrome.beta -d "$URL" >/dev/null 2>&1
else
    am start -a android.intent.action.VIEW -d "$URL" >/dev/null 2>&1
fi
