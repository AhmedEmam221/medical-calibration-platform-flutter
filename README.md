# MedCalibrate for Android

Flutter field engineer prototype. For supervised testing with fictional data. Both APKs are debug builds. They share the Android application ID, so installing one replaces the other. Their sessions and encrypted data are separate.

## Windows setup

Run in PowerShell with the existing Android Studio SDK, JBR, Flutter stable and Pixel_7_API_36 AVD. The tested Flutter version is 3.50.4 with Dart 3.14.4.

~~~powershell
Set-Location -LiteralPath 'D:\Emam\Front end\Flutter'
$env:JAVA_HOME = 'D:\MobileDev\android-studio\jbr'
$env:ANDROID_HOME = 'D:\MobileDev\Android\Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = 'D:\MobileDev\Android\user'
$env:ANDROID_AVD_HOME = 'D:\MobileDev\Android\avd'
$env:GRADLE_USER_HOME = 'D:\MobileDev\gradle'
$env:PUB_CACHE = 'D:\MobileDev\pub-cache'
$env:Path = "D:\MobileDev\flutter\bin;$env:ANDROID_HOME\platform-tools;$env:Path"
flutter --version
flutter doctor -v
flutter emulators
flutter pub get
# Skip launching if already running
flutter emulators --launch Pixel_7_API_36
adb wait-for-device
flutter devices
~~~

Use the Android device ID shown by flutter devices in place of emulator-5554 if different. First build needs network access for dependencies, SDK platforms and NDK 28.2.13676358.

## Choose a mode

~~~powershell
flutter run -d emulator-5554 --dart-define=DEMO_MODE=true
~~~

Demo runs on this device with fictional people and training records. Open the in-progress two-device visit, select Edit report and scroll to Measurements. The sync-problem icon on an existing report simulates a concurrent update. Use Profile to toggle offline work, sign out or reset both demo accounts. React demo data is independent.

~~~powershell
flutter run -d emulator-5554 --dart-define=DEMO_MODE=false --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
# Equivalent configuration
flutter run -d emulator-5554 --dart-define-from-file=config.example.json
~~~

Live is the default. Start a separately authorized Laravel instance reachable from Android. The emulator uses 10.0.2.2 for the host loopback. On hardware use a reachable HTTPS host. The client permits HTTP only for local addresses in debug. Never put credentials in defines. Only field engineers are admitted. Web scheduling, review and certificate issuance remain on Laravel and the web client.

## Field workflow

- Sign in online. My tasks shows the Monday–Sunday week in UTC. Tap a date again to clear it. Search by request number or description using the arrow. Select Unscheduled for undated tasks. History includes prior dates, cancellations, reassignments and issued certificates.
- Start an assigned visit online. Open each existing report before disconnecting. Work offline in Profile suppresses remote task and report access. Previously loaded data remains available. Only the author can edit a draft or returned report.
- Enter readings. Save draft writes locally, including incomplete values. Wait for the saved time before closing. Review validates the full form. Sync draft saves without submitting. Submit requires a separate confirmation.
- After reconnecting, open Drafts and retry pending work manually. Frozen operations preserve the exact attempted content. Compare on conflict before editing against the new version. Corrections need a revised draft. Signing out retains encrypted work for the same engineer and host. Clearing Android app data or uninstalling destroys it.
- Documents & history supports authenticated transfers online. Save downloads only to authorized locations. Files exported from the picker are outside app storage.

## Verify and build

~~~powershell
Set-Location -LiteralPath 'D:\Emam\Front end\Flutter'
dart format lib test integration_test
flutter analyze
flutter test
flutter test integration_test/recovery_test.dart -d emulator-5554 --dart-define=DEMO_MODE=true
$review = 'D:\Emam\MedCalibrate-Mobile-Review'
New-Item -ItemType Directory -Force -Path $review | Out-Null
flutter build apk --debug --dart-define=DEMO_MODE=true
if ($LASTEXITCODE -ne 0) { throw 'Demo build failed' }
Copy-Item 'build\app\outputs\flutter-apk\app-debug.apk' "$review\MedCalibrate-demo-debug.apk"
flutter build apk --debug --dart-define=DEMO_MODE=false --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
if ($LASTEXITCODE -ne 0) { throw 'Live build failed' }
Copy-Item 'build\app\outputs\flutter-apk\app-debug.apk' "$review\MedCalibrate-live-debug.apk"
adb -s emulator-5554 install -r "$review\MedCalibrate-demo-debug.apk"
adb -s emulator-5554 shell am start -n com.example.medcalibrate_mobile/.MainActivity
~~~

See [handoff](docs/handoff.md) for scope, integration details and limitations.
