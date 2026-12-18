# Keep MainActivity, MethodChannels, and FileProvider intact
-keep class com.nga.material.** { *; }
-keep class androidx.core.content.FileProvider { *; }

# Flutter's own proguard rules are injected automatically by Flutter Gradle Plugin;
# do NOT wildcard-keep io.flutter.** (which pulls in unused Play Core deferred components).
-dontwarn com.google.android.play.core.**
-dontwarn android.window.BackEvent
-dontwarn com.pichillilorenzo.**
-dontwarn javax.**
-dontwarn org.slf4j.**
-dontwarn com.google.errorprone.**
-dontwarn com.google.j2objc.**
