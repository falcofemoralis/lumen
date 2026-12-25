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

// MMKV 2.x from Tencent ships native libraries for 64-bit ABIs only, so the plugin
// fails on armeabi-v7a TV boxes. This fork has the same Java API and Flutter FFI
// exports for every ABI; it is also the exact build react-native-mmkv uses, so the
// files stay readable by both apps.
subprojects {
    configurations.configureEach {
        resolutionStrategy.dependencySubstitution {
            substitute(module("com.tencent:mmkv"))
                .using(module("io.github.zhongwuzw:mmkv:2.4.1"))
                .because("com.tencent:mmkv 2.x has no 32-bit native libraries")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
