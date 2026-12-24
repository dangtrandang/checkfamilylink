#!/system/bin/sh
# Magisk Uninstall Script
# Family Link Lock Cleanup Module

# This script runs when Magisk uninstalls the module.
# 1. Kill the Web UI server
pkill -f "httpd -p 8080" >/dev/null 2>&1

# 2. Restore notification bubbles back to default (1)
settings put secure notification_bubbles 1 >/dev/null 2>&1

# 3. Restore AppOps overlay permissions to default for all third-party apps
log -t FamilyLockModule "Restoring AppOps overlay permissions to default..."
packages=$(pm list packages -3 | cut -d: -f2)
for pkg in $packages; do
    [ -z "$pkg" ] && continue
    appops set "$pkg" SYSTEM_ALERT_WINDOW default >/dev/null 2>&1
    appops set "$pkg" 10020 default >/dev/null 2>&1
    appops set "$pkg" 10021 default >/dev/null 2>&1
    appops set "$pkg" RUN_ANY_IN_BACKGROUND default >/dev/null 2>&1
    appops set "$pkg" RUN_IN_BACKGROUND default >/dev/null 2>&1
    appops set "$pkg" START_FOREGROUND default >/dev/null 2>&1
done

# 4. Remove root internet firewall rules if active
MODDIR=$(dirname "$0")
if [ -f "$MODDIR/net_firewall.sh" ]; then
    . "$MODDIR/net_firewall.sh"
    remove_net_lock
fi

# 5. Clean up persistent files
rm -f /data/adb/familylock_state
rm -f /data/adb/familylock_whitelist.txt
rm -f /data/adb/familylock_net.conf
rm -f /data/adb/familylock_net_active
rm -f /data/adb/familylock_net_whitelist.txt
rm -f /data/adb/familylock_bg_block.txt
rm -f /data/adb/familylock_local_usage.txt
rm -f /data/adb/familylock_local_sessions.log
rm -f /data/adb/familylock_local_enforce
rm -f /data/adb/familylock_local_reset
rm -f /data/adb/familylock_screen_timeout
rm -f /data/adb/familylock_guard.log

log -t FamilyLockModule "Module uninstalled. Web UI stopped, notification bubbles restored, AppOps reset, and persistent configs cleaned up."
