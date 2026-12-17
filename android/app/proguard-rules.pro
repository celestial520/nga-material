# Keep Flutter engine & generated plugin registrants
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep MainActivity, MethodChannels, and FileProvider intact
-keep class com.nga.material.** { *; }
-keep class androidx.core.content.FileProvider { *; }

# Guard against optional compile-time annotations / SDK classes referenced by Flutter plugins (e.g. flutter_inappwebview)
-dontwarn android.window.BackEvent
-dontwarn com.pichillilorenzo.**
-dontwarn javax.**
-dontwarn org.slf4j.**
-dontwarn com.google.errorprone.**
-dontwarn com.google.j2objc.**
