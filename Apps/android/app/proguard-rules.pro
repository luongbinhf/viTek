# Preserve JNI entry points and model classes called from libvitek_jni.so
-keep class io.github.luongbinhf.vitek.core.VitekCoreBridge { *; }
-keep class io.github.luongbinhf.vitek.core.VitekCoreBridge$* { *; }
