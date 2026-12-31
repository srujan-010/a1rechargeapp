# A1 Recharge R8 / ProGuard Rules
# Uses proguard-android-optimize.txt for full shrinking and obfuscation.

# Preserve line numbers and source file names for crash reporting / stack traces
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Keep MainActivity and its Flutter MethodChannel entry points
-keep class com.a1recharge.app.MainActivity { *; }

# Keep Flutter embedding and generated plugin registrant
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }

# Keep Razorpay SDK and WebView JS bridge interfaces
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class com.razorpay.** { *; }
-dontwarn com.razorpay.**

# Keep Gson / JSON model annotations if used by native SDKs
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod

# Suppress harmless missing-class warnings from optional transitive dependencies
-dontwarn org.slf4j.**
-dontwarn javax.annotation.**
-dontwarn com.google.errorprone.annotations.**

# Flutter deferred components reference Play Core classes not bundled by default
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
