"""Vá AndroidManifest.xml do `flutter create` sinh ra: quyền, TTS, tên app."""
import pathlib
import re

p = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text(encoding="utf-8")

perms = [
    "INTERNET",
    "ACCESS_FINE_LOCATION",
    "ACCESS_COARSE_LOCATION",
    "FOREGROUND_SERVICE",
    "FOREGROUND_SERVICE_LOCATION",
    "POST_NOTIFICATIONS",
    "VIBRATE",
    "WAKE_LOCK",
    "SYSTEM_ALERT_WINDOW",  # cửa sổ nổi (flutter_overlay_window)
    "FOREGROUND_SERVICE_SPECIAL_USE",
]
add = "".join(
    f'    <uses-permission android:name="android.permission.{x}"/>\n'
    for x in perms
    if f'android.permission.{x}"' not in s
)
s = s.replace("<application", add + "    <application", 1)

tts = '<intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>'
if "TTS_SERVICE" not in s:
    if "</queries>" in s:
        s = s.replace("</queries>", f"    {tts}\n    </queries>", 1)
    else:
        s = s.replace(
            "<application", f"    <queries>\n        {tts}\n    </queries>\n    <application", 1
        )

s = re.sub(r'android:label="[^"]*"', 'android:label="Cảnh báo tốc độ"', s, count=1)

# Dịch vụ của cửa sổ nổi (flutter_overlay_window): plugin không tự khai báo, phải thêm tay
overlay_service = (
    '        <service android:name="flutter.overlay.window.flutter_overlay_window.OverlayService"\n'
    '            android:exported="false"\n'
    '            android:foregroundServiceType="specialUse">\n'
    '            <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"\n'
    '                android:value="Hiển thị tốc độ, giới hạn và camera trong cửa sổ nổi"/>\n'
    '        </service>\n'
)
if "OverlayService" not in s:
    s = s.replace("</application>", overlay_service + "    </application>", 1)

p.write_text(s, encoding="utf-8")
print("Patched", p)


# --- Nâng Kotlin Gradle plugin: flutter_tts (và các plugin mới) cần Kotlin >= 2.x ---
KOTLIN_VERSION = "2.1.0"

for name in ("android/settings.gradle", "android/settings.gradle.kts"):
    f = pathlib.Path(name)
    if f.exists():
        t = f.read_text(encoding="utf-8")
        t2 = re.sub(
            r'(org\.jetbrains\.kotlin\.android"\)?\s*version\s*\(?"?)[0-9.]+',
            lambda m: m.group(1) + KOTLIN_VERSION,
            t,
        )
        f.write_text(t2, encoding="utf-8")
        print("Kotlin plugin ->", KOTLIN_VERSION, "in", f, "(changed)" if t != t2 else "(no change)")

# Dự án cũ (trước Flutter 3.19) khai báo kotlin_version trong build.gradle
for name in ("android/build.gradle", "android/build.gradle.kts"):
    f = pathlib.Path(name)
    if f.exists():
        t = f.read_text(encoding="utf-8")
        t2 = re.sub(
            r"(ext\.kotlin_version\s*=\s*['\"])[0-9.]+",
            lambda m: m.group(1) + KOTLIN_VERSION,
            t,
        )
        if t != t2:
            f.write_text(t2, encoding="utf-8")
            print("ext.kotlin_version ->", KOTLIN_VERSION, "in", f)


# --- flutter_tts cần compileSdk 36 và minSdk 24 ---
COMPILE_SDK = 36
MIN_SDK = 24

for name in ("android/app/build.gradle", "android/app/build.gradle.kts"):
    f = pathlib.Path(name)
    if f.exists():
        t = f.read_text(encoding="utf-8")
        t2 = re.sub(
            r"^(\s*)compileSdk(?:Version)?\b[ \t]*=?[ \t]*[^\n]+",
            rf"\1compileSdk = {COMPILE_SDK}",
            t,
            flags=re.M,
        )
        t2 = re.sub(
            r"^(\s*)minSdk(?:Version)?\b[ \t]*=?[ \t]*[^\n]+",
            rf"\1minSdk = {MIN_SDK}",
            t2,
            flags=re.M,
        )
        f.write_text(t2, encoding="utf-8")
        print(f"compileSdk={COMPILE_SDK}, minSdk={MIN_SDK} in", f, "(changed)" if t != t2 else "(no change)")

# AGP cũ chỉ cảnh báo với compileSdk mới; tắt cảnh báo cho gọn
gp = pathlib.Path("android/gradle.properties")
if gp.exists():
    g = gp.read_text(encoding="utf-8")
    if "suppressUnsupportedCompileSdk" not in g:
        gp.write_text(
            g.rstrip("\n") + f"\nandroid.suppressUnsupportedCompileSdk={COMPILE_SDK}\n",
            encoding="utf-8",
        )
        print("Added suppressUnsupportedCompileSdk to", gp)



# --- Khoá ký cố định: mọi bản build ký cùng một khoá để cài đè lên bản cũ (không cần gỡ app) ---
import shutil
import sys

props = {}
kp = pathlib.Path("tool/keystore.properties")
if kp.exists():
    for line in kp.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            props[k.strip()] = v.strip()

ks_file = pathlib.Path("tool") / props.get("storeFile", "release.jks")
if not props or not ks_file.exists():
    print("CẢNH BÁO: không có tool/keystore.properties hoặc keystore -> APK ký bằng khoá debug (mỗi lần build một khoá khác).")
else:
    shutil.copy(ks_file, "android/app/release.jks")

    def groovy_str(x):
        return "'" + x.replace("\\", "\\\\").replace("'", "\\'") + "'"

    def kotlin_str(x):
        return '"' + x.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$") + '"'

    patched = False
    for name in ("android/app/build.gradle", "android/app/build.gradle.kts"):
        f = pathlib.Path(name)
        if not f.exists():
            continue
        t = f.read_text(encoding="utf-8")
        if "release.jks" in t:
            patched = True
            continue
        kts = name.endswith(".kts")
        if kts:
            block = (
                "    signingConfigs {\n"
                '        create("release") {\n'
                '            storeFile = file("release.jks")\n'
                f"            storePassword = {kotlin_str(props['storePassword'])}\n"
                f"            keyAlias = {kotlin_str(props['keyAlias'])}\n"
                f"            keyPassword = {kotlin_str(props.get('keyPassword', props['storePassword']))}\n"
                "        }\n"
                "    }\n\n"
            )
            use = 'signingConfig = signingConfigs.getByName("release")'
        else:
            block = (
                "    signingConfigs {\n"
                "        release {\n"
                "            storeFile file('release.jks')\n"
                f"            storePassword {groovy_str(props['storePassword'])}\n"
                f"            keyAlias {groovy_str(props['keyAlias'])}\n"
                f"            keyPassword {groovy_str(props.get('keyPassword', props['storePassword']))}\n"
                "        }\n"
                "    }\n\n"
            )
            use = "signingConfig = signingConfigs.release"

        m = re.search(r"^[ \t]*buildTypes\s*\{", t, flags=re.M)
        if not m:
            continue
        t = t[: m.start()] + block + t[m.start():]

        t2 = re.sub(
            r"signingConfig\s*=?\s*signingConfigs(?:\.getByName\(\s*[\"']debug[\"']\s*\)|\.debug)",
            use,
            t,
        )
        if t2 == t:
            t2 = re.sub(
                r"(buildTypes\s*\{\s*(?:getByName\(\s*[\"']release[\"']\s*\)|release)\s*\{)",
                lambda mm: mm.group(1) + "\n            " + use,
                t,
                count=1,
            )
        if t2 == t:
            continue
        f.write_text(t2, encoding="utf-8")
        print("Đã cấu hình khoá ký cố định trong", f)
        patched = True
        break

    if not patched:
        print("LỖI: không vá được build.gradle để dùng khoá ký cố định (cấu trúc file lạ).")
        sys.exit(1)
