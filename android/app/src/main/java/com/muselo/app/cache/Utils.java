package com.muselo.app.cache;

import android.content.Context;

import java.io.File;

public class Utils {
  /**
   * 递归获取目录文件大小（含子目录自身的 length）
   *
   * @param dir 目录；null 或非目录返回 0
   * @return 字节数
   */
  static public long getDirSize(File dir) {
    if (dir == null || !dir.isDirectory()) return 0;
    long dirSize = 0;
    File[] files = dir.listFiles();
    if (files == null) return dirSize;
    for (File file : files) {
      if (file.isFile()) {
        dirSize += file.length();
      } else if (file.isDirectory()) {
        dirSize += file.length();
        dirSize += getDirSize(file);
      }
    }
    return dirSize;
  }

  /**
   * 判断当前系统 SDK 版本是否不低于目标版本
   *
   * @param VersionCode 目标 SDK_INT
   * @return SDK_INT >= VersionCode
   */
  static public boolean isMethodsCompat(int VersionCode) {
    int currentVersion = android.os.Build.VERSION.SDK_INT;
    return currentVersion >= VersionCode;
  }

  static public File getExternalCacheDir(Context context) {

    return context.getExternalCacheDir();
  }

  /**
   * 递归删除目录下最后修改时间早于 curTime 的文件和子目录
   *
   * @param dir 缓存目录
   * @param curTime 截止时间（毫秒）
   * @return 删除的条目数
   */
  static public int clearCacheFolder(File dir, long curTime) {
    int deletedFiles = 0;
    if (dir == null || !dir.isDirectory()) return deletedFiles;
    File[] files = dir.listFiles();
    if (files == null) return deletedFiles;
    try {
      for (File child : files) {
        if (child.isDirectory()) {
          deletedFiles += clearCacheFolder(child, curTime);
        }
        if (child.lastModified() < curTime) {
          if (child.delete()) {
            deletedFiles++;
          }
        }
      }
    } catch (Exception e) {
      e.printStackTrace();
    }
    return deletedFiles;
  }
}
