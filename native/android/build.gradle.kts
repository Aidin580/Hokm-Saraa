allprojects {
    repositories {
        google()
        mavenCentral()
        // Cafe Bazaar publishes its BazaarUpdater SDK (in-app update flow)
        // on JitPack only. Last in the list: Gradle still resolves everything
        // else from the usual mirrors before reaching out to jitpack.io.
        maven { url = uri("https://jitpack.io") }
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
