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
subprojects {
    project.evaluationDependsOn(":app")
}

// AGP's lint crashes on this toolchain (JavaDocParser NoSuchMethodError inside
// plugin modules), which fails a release build for no real reason. Lint is not
// part of what we verify; the Dart analyzer and the tests are.
subprojects {
    tasks.matching { it.name.startsWith("lintVital") || it.name.startsWith("lint") }
        .configureEach { enabled = false }
}


tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
