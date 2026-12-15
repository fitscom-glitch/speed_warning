"""Vá AndroidManifest.xml do `flutter create` sinh ra: quyền, TTS, tên app, Google Maps key."""
import os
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


# --- Google Maps API key (từ GitHub secret MAPS_API_KEY) ---
maps_key = os.environ.get("MAPS_API_KEY", "").strip()
mp = pathlib.Path("android/app/src/main/AndroidManifest.xml")
m = mp.read_text(encoding="utf-8")
if maps_key and "com.google.android.geo.API_KEY" not in m:
    meta = (
        '\n        <meta-data android:name="com.google.android.geo.API_KEY"'
        f' android:value="{maps_key}"/>'
    )
    m = re.sub(r"(<application\b[^>]*>)", lambda x: x.group(1) + meta, m, count=1)
    mp.write_text(m, encoding="utf-8")
    print("Added Google Maps API key to manifest (value hidden)")
elif not maps_key:
    print("MAPS_API_KEY empty: map will be disabled in this build")
