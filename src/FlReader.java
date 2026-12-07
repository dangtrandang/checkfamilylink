import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.os.Looper;
import java.io.File;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class FlReader {
    private static int decodeProtoField1Varint(byte[] data) {
        if (data == null || data.length < 2) return -1;
        int i = 0;
        while (i < data.length) {
            int tag = data[i++] & 0xFF;
            int fieldNum = tag >>> 3;
            int wireType = tag & 0x07;
            if (wireType == 0) {
                long val = 0;
                int shift = 0;
                while (i < data.length) {
                    int b = data[i++] & 0xFF;
                    val |= (long) (b & 0x7F) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
                if (fieldNum == 1) return (int) val;
            } else if (wireType == 2) {
                int len = 0;
                int shift = 0;
                while (i < data.length) {
                    int b = data[i++] & 0xFF;
                    len |= (b & 0x7F) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
                i += len;
            } else if (wireType == 1) {
                i += 8;
            } else if (wireType == 5) {
                i += 4;
            } else {
                break;
            }
        }
        return -1;
    }

    private static List<String> extractPackages(byte[] data) {
        Set<String> set = new HashSet<>();
        if (data == null || data.length == 0) return new ArrayList<>();
        StringBuilder sb = new StringBuilder(data.length);
        for (byte b : data) {
            int c = b & 0xFF;
            sb.append((c >= 32 && c < 127) ? (char) c : ' ');
        }
        Pattern p = Pattern.compile("[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z0-9_]+)+");
        Matcher m = p.matcher(sb.toString());
        while (m.find()) {
            String pkg = m.group();
            if (pkg.length() >= 5 && pkg.contains(".")) {
                set.add(pkg);
            }
        }
        List<String> list = new ArrayList<>(set);
        Collections.sort(list);
        return list;
    }

    private static Map<String, String> loadInstalledLabels(Set<String> pkgs) {
        Map<String, String> labels = new HashMap<>();
        if (pkgs.isEmpty()) return labels;
        try {
            if (Looper.getMainLooper() == null) {
                Looper.prepareMainLooper();
            }
            Class<?> atClass = Class.forName("android.app.ActivityThread");
            Method sysMain = atClass.getMethod("systemMain");
            Object at = sysMain.invoke(null);
            Method getCtx = atClass.getMethod("getSystemContext");
            Context ctx = (Context) getCtx.invoke(at);
            PackageManager pm = ctx.getPackageManager();
            for (String pkg : pkgs) {
                try {
                    ApplicationInfo ai = pm.getApplicationInfo(pkg, 0);
                    CharSequence cs = pm.getApplicationLabel(ai);
                    if (cs != null && cs.length() > 0) {
                        String lbl = cs.toString().replace("|", " ").replace("\n", " ").replace("\r", "").trim();
                        if (!lbl.isEmpty()) {
                            labels.put(pkg, lbl);
                        }
                    }
                } catch (Throwable ignored) {}
            }
        } catch (Throwable ignored) {}
        return labels;
    }

    public static void main(String[] args) {
        if (args.length < 1) {
            System.err.println("Usage: FlReader <db_path>");
            System.exit(1);
        }
        File f = new File(args[0]);
        if (!f.exists()) {
            System.err.println("DB not found: " + args[0]);
            System.exit(2);
        }
        SQLiteDatabase db = null;
        try {
            db = SQLiteDatabase.openDatabase(args[0], null, SQLiteDatabase.OPEN_READONLY);
            Set<String> allPkgs = new HashSet<>();

            // 1. App Time Limits (PolicyEntity type = 30)
            Cursor c = db.rawQuery(
                "SELECT subKey, value FROM PolicyEntity WHERE type = 30 ORDER BY subKey ASC", null);
            while (c.moveToNext()) {
                String pkg = c.getString(0);
                byte[] val = c.getBlob(1);
                int mins = decodeProtoField1Varint(val);
                if (pkg != null && !pkg.isEmpty() && mins >= 0) {
                    System.out.println("LIMIT|" + pkg + "|" + mins);
                    allPkgs.add(pkg);
                }
            }
            c.close();

            // 2. Always Allowed Apps (PolicyEntity type = 32)
            c = db.rawQuery("SELECT value FROM PolicyEntity WHERE type = 32", null);
            Set<String> alwaysSet = new HashSet<>();
            while (c.moveToNext()) {
                alwaysSet.addAll(extractPackages(c.getBlob(0)));
            }
            c.close();
            List<String> alwaysList = new ArrayList<>(alwaysSet);
            Collections.sort(alwaysList);
            for (String pkg : alwaysList) {
                System.out.println("ALWAYS|" + pkg);
                allPkgs.add(pkg);
            }

            // 3. Daily Screen Time Limits (ScreenTimeEntity)
            c = db.rawQuery(
                "SELECT dayOfWeek, enabled, usageQuotaMinutes FROM ScreenTimeEntity ORDER BY dayOfWeek ASC", null);
            while (c.moveToNext()) {
                int day = c.getInt(0);
                int enabled = c.getInt(1);
                int mins = c.getInt(2);
                System.out.println("SCREEN|" + day + "|" + enabled + "|" + mins);
            }
            c.close();

            // 4. Today's App Usage (AppUsageEntity)
            c = db.rawQuery(
                "SELECT packageName, usageMillisToday FROM AppUsageEntity WHERE usageMillisToday >= 60000 ORDER BY usageMillisToday DESC", null);
            while (c.moveToNext()) {
                String pkg = c.getString(0);
                long ms = c.getLong(1);
                long mins = Math.round(ms / 60000.0);
                if (pkg != null && !pkg.isEmpty()) {
                    System.out.println("USAGE|" + pkg + "|" + mins);
                    allPkgs.add(pkg);
                }
            }
            c.close();

            // 5. Dynamic real app labels from PackageManager on device
            Map<String, String> labels = loadInstalledLabels(allPkgs);
            List<String> sortedPkgs = new ArrayList<>(labels.keySet());
            Collections.sort(sortedPkgs);
            for (String pkg : sortedPkgs) {
                System.out.println("LABEL|" + pkg + "|" + labels.get(pkg));
            }
        } catch (Throwable t) {
            System.err.println("ERR: " + t.getMessage());
            System.exit(3);
        } finally {
            if (db != null) {
                try { db.close(); } catch (Throwable ignored) {}
            }
        }
    }
}
