import org.jetbrains.kotlin.gradle.dsl.KotlinVersion
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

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
subprojects {
    val enforceKotlin2 = Action<Project> {
        tasks.withType(KotlinCompile::class.java).configureEach {
            compilerOptions {
                val currentLang = languageVersion.orNull
                if (currentLang != null && currentLang < KotlinVersion.KOTLIN_2_0) {
                    languageVersion.set(KotlinVersion.KOTLIN_2_0)
                }
                val currentApi = apiVersion.orNull
                if (currentApi != null && currentApi < KotlinVersion.KOTLIN_2_0) {
                    apiVersion.set(KotlinVersion.KOTLIN_2_0)
                }
            }
        }
    }
    if (state.executed) {
        enforceKotlin2.execute(this)
    } else {
        afterEvaluate(enforceKotlin2)
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
