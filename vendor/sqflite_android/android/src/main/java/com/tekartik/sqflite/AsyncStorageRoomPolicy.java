package com.tekartik.sqflite;

import android.app.ActivityManager;
import android.content.Context;
import android.database.sqlite.SQLiteDatabase;
import android.os.Build;

/** Android AsyncStorage behavior selected by Room 2.4.3 in the original app. */
final class AsyncStorageRoomPolicy {
    private AsyncStorageRoomPolicy() {}

    static boolean applies(Context context, String path) {
        return context.getDatabasePath("AsyncStorage").getPath().equals(path);
    }

    static boolean useWriteAheadLogging(Context context) {
        if (Build.VERSION.SDK_INT < 16) return false;
        ActivityManager manager = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
        return manager != null && (Build.VERSION.SDK_INT < 19 || !manager.isLowRamDevice());
    }

    static void beginTransaction(SQLiteDatabase database) {
        // Match RoomDatabase.internalBeginTransaction's real native route.
        if (Build.VERSION.SDK_INT >= 16 && database.isWriteAheadLoggingEnabled()) {
            database.beginTransactionNonExclusive();
        } else {
            database.beginTransaction();
        }
    }
}
