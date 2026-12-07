import com.android.build.api.dsl.LibraryExtension
import org.gradle.api.Project

/**
 * AGP 8+ requires every Android module to declare a namespace. Some older
 * Flutter plugins (for example blue_thermal_printer 1.2.3) still only declare
 * the package in their AndroidManifest.xml. Keep this compatibility fix in
 * the application build instead of editing packages in the pub cache.
 */
fun Project.legacyPluginNamespace(): String {
    val manifest = file("src/main/AndroidManifest.xml")
    val manifestPackage = manifest.takeIf { it.isFile }
        ?.readText()
        ?.let { text ->
            Regex("""<manifest\b[^>]*\bpackage\s*=\s*["']([^"']+)["']""")
                .find(text)
                ?.groupValues
                ?.get(1)
        }

    return manifestPackage
        ?: "dev.flutter.legacy.plugin_${name.replace(Regex("[^A-Za-z0-9_]"), "_")}".lowercase()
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
    // This callback is registered before each plugin project is evaluated, so
    // AGP sees the namespace while it creates that library's variants.
    pluginManager.withPlugin("com.android.library") {
        extensions.configure<LibraryExtension> {
            if (namespace == null) {
                namespace = project.legacyPluginNamespace()
            }
        }
    }

    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
