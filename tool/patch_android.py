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
