plugins {
    id("com.google.gms.google-services") version "4.6.0" apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Some unmaintained plugins hardcode an old compileSdk (e.g. flutter_keyboard_visibility
// 6.0.0 uses 31), which current AndroidX libraries reject. Compile every Android library
// plugin against at least API 36. Must be registered before evaluationDependsOn below.
subprojects {
    afterEvaluate {
        val android = extensions.findByName("android")
        if (plugins.hasPlugin("com.android.library") &&
            android is com.android.build.gradle.BaseExtension
        ) {
            val current = android.compileSdkVersion?.removePrefix("android-")?.toIntOrNull() ?: 0
            if (current < 36) android.compileSdkVersion(36)
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
