Upstream: sqflite_android 2.4.1, https://pub.dev/packages/sqflite_android/versions/2.4.1
Source: https://github.com/tekartik/sqflite/tree/master/sqflite_android
The complete local published package and BSD-2-Clause LICENSE are retained.
Only Database.java changes; AsyncStorageRoomPolicy.java is added.
AsyncStorage uses original Room 2.4.3 AUTOMATIC selection and native transaction entry.
Other paths retain upstream behavior. No fixture, deadline or failure handling is relaxed.
