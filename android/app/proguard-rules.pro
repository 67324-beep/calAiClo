# kotlinx.serialization ships its own consumer rules; keep our @Serializable models' serializers.
-keepclassmembers @kotlinx.serialization.Serializable class com.example.calai.** {
    *** Companion;
    kotlinx.serialization.KSerializer serializer(...);
}
