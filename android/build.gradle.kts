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
// webview_flutter_android exige que tous les modules compilent contre
// l'API 36, et permission_handler_android 14.x (symboles API 37 :
// ACCESS_LOCAL_NETWORK, VERSION_CODES.CINNAMON_BUN) contre l'API 37 ;
// kkiapay_flutter_sdk reste sur 34 sans ce forçage.
// Le afterEvaluate doit être enregistré AVANT l'évaluation forcée de :app.
subprojects {
    afterEvaluate {
        extensions.findByName("android")?.let { ext ->
            (ext as? com.android.build.gradle.BaseExtension)?.apply {
                compileSdkVersion(37)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
