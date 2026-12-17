"""Run after `flutter create . --platforms=android,ios,web`. Idempotent. Adds location permission + cleartext HTTP for local backend dev."""
import pathlib, re

root = pathlib.Path(__file__).resolve().parents[1]

man = root / "android/app/src/main/AndroidManifest.xml"
if man.exists():
    s = man.read_text()
    for perm in ("android.permission.INTERNET", "android.permission.ACCESS_FINE_LOCATION", "android.permission.ACCESS_COARSE_LOCATION"):
        if perm not in s:
            s = s.replace("<application", f'<uses-permission android:name="{perm}"/>\n    <application', 1)
    if "usesCleartextTraffic" not in s:   # dev only: backend is plain http on the LAN / 10.0.2.2
        s = s.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
    man.write_text(s)
    print("patched", man)

plist = root / "ios/Runner/Info.plist"
if plist.exists():
    s = plist.read_text()
    if "NSLocationWhenInUseUsageDescription" not in s:
        s = s.replace("</dict>\n</plist>", "\t<key>NSLocationWhenInUseUsageDescription</key>\n\t<string>Jaunt uses your location to follow your route and detect where you are.</string>\n</dict>\n</plist>")
    if "NSAllowsLocalNetworking" not in s:  # dev only: plain http to a local backend
        s = s.replace("</dict>\n</plist>", "\t<key>NSAppTransportSecurity</key>\n\t<dict><key>NSAllowsLocalNetworking</key><true/></dict>\n</dict>\n</plist>")
    plist.write_text(s)
    print("patched", plist)
