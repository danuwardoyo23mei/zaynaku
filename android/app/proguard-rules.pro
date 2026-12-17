# Preserve generic signatures, annotations, and inner/enclosing class metadata
# required by Gson TypeToken, RuntimeTypeAdapterFactory, and Flutter plugins.
-keepattributes Signature,*Annotation*,EnclosingMethod,InnerClasses

# Zaynaku MainActivity & MethodChannel entrypoint
-keep class com.zaynaku.app.zaynaku.** { *; }

# flutter_local_notifications + Gson serialization for zonedSchedule & BroadcastReceivers
-keep class com.dexterous.** { *; }
-keepclassmembers class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keepclassmembers class com.google.gson.** { *; }
-keep class * extends com.google.gson.TypeAdapter { *; }
-keep class * extends com.google.gson.TypeAdapterFactory { *; }
-keep class * extends com.google.gson.JsonSerializer { *; }
-keep class * extends com.google.gson.JsonDeserializer { *; }
-keep class * extends com.google.gson.reflect.TypeToken { *; }
-keepclassmembers class * extends com.google.gson.reflect.TypeToken { *; }
-keep class sun.misc.Unsafe { *; }
-dontwarn sun.misc.Unsafe
-dontwarn java.lang.invoke.*

# WorkManager + workmanager_android background dispatcher & Pigeon API
-keep class dev.fluttercommunity.workmanager.** { *; }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Other Android plugins used during login, storage, connectivity, and DB access
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-keep class com.llfbandit.app_links.** { *; }
-keep class dev.fluttercommunity.plus.connectivity.** { *; }
-keep class io.flutter.plugins.** { *; }
