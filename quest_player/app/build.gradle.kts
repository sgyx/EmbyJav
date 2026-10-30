import java.util.Properties

plugins {
  alias(libs.plugins.android.application)
  alias(libs.plugins.jetbrains.kotlin.android)
  alias(libs.plugins.jetbrains.kotlin.plugin.compose)
}

// 发布签名：quest_player/key.properties（不提交）指向密钥文件，路径相对 quest_player/。
// 传到 Meta 的发布渠道后签名就不能再换（换了只能在后台另建应用、头显上卸载重装），所以和 EmbyJav 安卓版一样固定一把。
// 没有 key.properties 时退回调试签名：调试密钥每台电脑不一样，这样编的包只能 adb 自己装，不能上传。
val keyProps =
    Properties().apply {
      val f = rootProject.file("key.properties")
      if (f.exists()) f.inputStream().use { load(it) }
    }

// 版本号用提交数：每次上传都必须比上一次大，手改容易忘；同一个提交传第二次会被拒，先提交再编。
// 要指定时 `./gradlew assembleRelease -PversionCode=123`。
val gitVersionCode: Int =
    (findProperty("versionCode") as String?)?.toInt()
        ?: runCatching {
              providers.exec { commandLine("git", "rev-list", "--count", "HEAD") }
                  .standardOutput.asText.get().trim().toInt()
            }
            .getOrDefault(1)

android {
  namespace = "com.localemby.vrplayer"
  compileSdk = 34

  defaultConfig {
    applicationId = "com.localemby.vrplayer"
    // Horizon OS 是 Android 14（API 34）；这个 App 只在 Quest 上用
    minSdk = 34
    targetSdk = 34
    versionCode = gitVersionCode
    versionName = "0.1.$gitVersionCode"
    // Quest 3 只有 arm64，其他架构的原生库不打进来（包从 80 MB 降下来）
    ndk { abiFilters += "arm64-v8a" }
  }

  if (!keyProps.isEmpty) {
    signingConfigs {
      create("release") {
        storeFile = rootProject.file(keyProps.getProperty("storeFile"))
        storePassword = keyProps.getProperty("storePassword")
        keyAlias = keyProps.getProperty("keyAlias")
        keyPassword = keyProps.getProperty("keyPassword")
      }
    }
  }

  buildTypes {
    // 清单里 libossdk 是不是必须（见 AndroidManifest.xml）：调试包要能装进普通安卓模拟器
    debug { manifestPlaceholders["ossdkRequired"] = "false" }
    release {
      manifestPlaceholders["ossdkRequired"] = "true"
      isMinifyEnabled = false
      signingConfig = signingConfigs.getByName(if (keyProps.isEmpty) "debug" else "release")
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
