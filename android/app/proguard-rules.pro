# DreamPOS release (R8). Tesseract4Android / Leptonica are called from JNI
# by class and field name: keep them so R8 does not strip or rename them.
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }
