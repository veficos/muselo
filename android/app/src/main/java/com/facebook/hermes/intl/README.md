# Pinned Hermes date formatting and collation

These Java files are derived from Hermes commit
`644c8be78af1eae7c138fa4093fb87f0f4f8db85`, the revision pinned by the original
React Native 0.73.11 application. Their source directory is
`lib/Platform/Intl/java/com/facebook/hermes/intl/` in facebook/hermes.

They are trimmed to what Muselo calls: `com.muselo.app.flutter.LocaleDate`
(`new DateTimeFormat(...).format(ms)`, the default date/time path for unnamed
user API labels) and `LocaleSort` (`new Collator(...).compare(...)`). Because
minSdk is 24, only the Android ICU (`android.icu`) implementations remain; the
pre-24 java.text/java.util.Locale branches, `supportedLocalesOf`,
`resolvedOptions` and `formatToParts` were removed. The kept code paths are
otherwise unchanged. It does not install a Hermes VM or expose arbitrary Intl
APIs to Dart. The app's locale setting is not an input.

The MIT license is retained in `docs/licenses/hermes.txt` and packaged in the
APK at `assets/licenses/hermes.txt`. Do not replace Android's locale data with a
bundled ICU4J dependency.

`LocaleSort` uses the same locked Collator and locale resolution classes for
list sorting. It calls them synchronously through JNI so sorting, list update
dispatch and clearing the fetching flag stay in one interaction task.
