# Release builds are shrunk by R8 (full mode with AGP 9).
#
# Google ML Kit (try-on pose detection) pulls in WorkManager 2.7, which
# creates its Room database by reflection (WorkDatabase_Impl). R8 full mode
# strips that constructor, and the app crashed at start-up with "Failed to
# create an instance of androidx.work.impl.WorkDatabase".
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
