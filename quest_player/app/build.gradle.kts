plugins {
  alias(libs.plugins.android.application)
  alias(libs.plugins.jetbrains.kotlin.android)
  alias(libs.plugins.jetbrains.kotlin.plugin.compose)
}

android {
  namespace = "com.localemby.vrplayer"
  compileSdk = 34
  ndkVersion = "28.2.13676358"

  externalNativeBuild {
    cmake {
      path = file("src/main/cpp/CMakeLists.txt")
      version = "3.22.1"
    }
  }

  defaultConfig {
    applicationId = "com.localemby.vrplayer"
    // Horizon OS 是 Android 14（API 34）；这个 App 只在 Quest 上用
    minSdk = 34
    targetSdk = 34
    versionCode = 1
    versionName = "0.1"
    // Quest 3 只有 arm64，其他架构的原生库不打进来（包从 80 MB 降下来）
    ndk { abiFilters += "arm64-v8a" }
  }

  buildTypes {
    // 清单里 libossdk 是不是必须（见 AndroidManifest.xml）：调试包要能装进普通安卓模拟器
    debug { manifestPlaceholders["ossdkRequired"] = "false" }
    release {
      manifestPlaceholders["ossdkRequired"] = "true"
      isMinifyEnabled = false
      // 试验版：用调试签名，`adb install` 就能装。正式做时再接 _secrets 里的发布签名
      signingConfig = signingConfigs.getByName("debug")
    }
  }
  buildFeatures { compose = true }
  packaging { resources.excludes.add("META-INF/LICENSE") }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
  kotlinOptions { jvmTarget = "17" }
  // 单测读仓库里 client/test/fixtures 下的共用样例
  testOptions { unitTests.all { it.systemProperty("repoRoot", rootDir.parentFile.absolutePath) } }
  lint {
    abortOnError = false
    checkReleaseBuilds = false
  }
}

dependencies {
  implementation(libs.androidx.core.ktx)
  implementation(libs.meta.spatial.sdk.base)
  implementation(libs.meta.spatial.sdk.compose)
  implementation(libs.meta.spatial.sdk.toolkit)
  implementation(libs.meta.spatial.sdk.vr)
  implementation(libs.androidx.activity.compose)
  implementation(platform(libs.androidx.compose.bom))
  implementation(libs.androidx.ui)
  implementation(libs.androidx.compose.material)
  implementation(libs.media3.exoplayer)
  // 只在 Mac 上跑单测用（作品规则和 EmbyJav 共用的测试样例），assembleRelease 不解析它们，Windows 编包不用多下载东西。
  // org.json：安卓自带的那份在 JVM 单测里是空壳，换成真的
  testImplementation("junit:junit:4.13.2")
  testImplementation("org.json:json:20240303")
}
