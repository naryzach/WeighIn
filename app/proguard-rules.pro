# Optimization & Obfuscation configuration for WeighIn

# Preserve attributes for debugging, reflection, and stack traces
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable

# Preserve Room database entities and DAOs
-keep class com.naryzach.weighin.data.Measurement { *; }
-keep interface com.naryzach.weighin.data.MeasurementDao { *; }
-keep class * extends androidx.room.RoomDatabase { *; }

# Preserve Settings data model
-keep class com.naryzach.weighin.data.Settings { *; }

# Keep Enum values and valueOf methods
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Health Connect records
-keep class androidx.health.connect.client.records.** { *; }
