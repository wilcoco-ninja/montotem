# Règles R8/ProGuard MonTotem (build release, minifyEnabled + shrinkResources).

# Flutter conserve ses propres règles via le plugin Gradle ; on complète pour
# les plugins qui font de la réflexion ou du JSON.

# flutter_secure_storage (Keystore/EncryptedSharedPreferences) : éviter la
# suppression des entrées de service Android référencées par réflexion.
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-dontwarn com.it_nomads.fluttersecurestorage.**

# Conserver les métadonnées Kotlin exigées par la réflexion des plugins
# (coroutines, sérialisation) et les annotations/signatures génériques.
-keep class kotlin.Metadata { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-dontwarn kotlin.**
-dontwarn kotlinx.**

# Suppressions de warnings connus et non bloquants (annotations absentes du
# classpath à l'exécution).
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**
