package com.muselo.app.flutter;

import android.content.Context;
import android.os.storage.StorageManager;
import java.lang.reflect.Array;
import java.lang.reflect.Method;
import java.util.ArrayList;

/** Root enumeration from lyswhut/react-native-file-system, commit
 * fcb0e6f55af684ac60598c720c77cfe0502f2c65 (MIT, copyright 2023 lyswhut).
 * Keep native order, duplicates and partial results when reflection fails.
 * License: assets/licenses/react-native-file-system.txt.
 */
public final class ExternalStoragePaths {
  private ExternalStoragePaths() {}
  public static ArrayList<String> getExternalStoragePaths(Context mContext) {
    StorageManager mStorageManager = (StorageManager) mContext.getSystemService(Context.STORAGE_SERVICE);
    Class<?> storageVolumeClazz;
    ArrayList<String> paths = new ArrayList<>();
    try {
      storageVolumeClazz = Class.forName("android.os.storage.StorageVolume");
      Method getVolumeList = mStorageManager.getClass().getMethod("getVolumeList");
      Method getPath = storageVolumeClazz.getMethod("getPath");
      Object result = getVolumeList.invoke(mStorageManager);
      final int length = Array.getLength(result);
      for (int i = 0; i < length; i++) {
        Object storageVolumeElement = Array.get(result, i);
        String path = (String) getPath.invoke(storageVolumeElement);
        paths.add(path);
      }
    } catch (Exception e) {
      e.printStackTrace();
    }
    return paths;
  }
}
