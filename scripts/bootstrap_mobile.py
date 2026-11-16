"""Generate official platform runners using your Flutter SDK; keep custom Dart source."""
from pathlib import Path
import os
import plistlib
import shutil
import subprocess
import sys
import re

# Explicit CI signals skip Flutter's optional cloud-metadata bot detection.
os.environ.setdefault('CI', 'true')
os.environ.setdefault('BOT', 'true')
os.environ.setdefault('FLUTTER_SUPPRESS_ANALYTICS', 'true')
os.environ.setdefault('DART_SUPPRESS_ANALYTICS', 'true')

root=Path(__file__).resolve().parents[1]
mobile=root/'mobile'
flutter=shutil.which('flutter')
configure_only = '--configure-only' in sys.argv
if not flutter and not configure_only: raise SystemExit('Install Flutter SDK, add flutter to PATH, then rerun this script.')
cmd=[flutter,'create','--platforms=android,ios','--org','com.grinomusic','--project-name','grinobeats','--no-pub','.']
if not configure_only: subprocess.run(cmd,cwd=mobile,check=True)
# Remove Flutter's generated sample test, which targets its unrelated counter app.
sample=mobile/'test'/'widget_test.dart'
if sample.exists() and 'MyApp' in sample.read_text(): sample.unlink()
manifest=mobile/'android/app/src/main/AndroidManifest.xml'
s=manifest.read_text()
if 'android.permission.INTERNET' not in s: s=s.replace('<application','<uses-permission android:name="android.permission.INTERNET"/>\n    <application',1)
s=s.replace('android:label="grinobeats"','android:label="GrinoBeats"')
if 'android:allowBackup' not in s: s=s.replace('<application','<application android:allowBackup="false"',1)
manifest.write_text(s)
debug=mobile/'android/app/src/debug/AndroidManifest.xml'
debug.parent.mkdir(parents=True,exist_ok=True)
debug.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><uses-permission android:name="android.permission.INTERNET"/><application android:usesCleartextTraffic="true"/></manifest>')
gradle=mobile/'android/app/build.gradle.kts'
if gradle.exists():
    s=gradle.read_text()
    s=re.sub(r'minSdk\s*=\s*flutter.minSdkVersion','minSdk = 24',s)
    if 'GRINO_KEYSTORE' not in s:
        signing='''
    signingConfigs {
        create("release") {
            val location = System.getenv("GRINO_KEYSTORE")
            if (!location.isNullOrEmpty()) {
                storeFile = file(location)
                storePassword = System.getenv("GRINO_STORE_PASSWORD")
                keyAlias = System.getenv("GRINO_KEY_ALIAS")
                keyPassword = System.getenv("GRINO_KEY_PASSWORD")
            }
        }
    }
'''
        s=s.replace('    buildTypes {',signing+'\n    buildTypes {')
        s=s.replace('signingConfigs.getByName("debug")','signingConfigs.getByName("release")')
        s+='''
if (gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) } && System.getenv("GRINO_KEYSTORE").isNullOrEmpty()) {
    throw GradleException("Set GRINO_KEYSTORE, GRINO_STORE_PASSWORD, GRINO_KEY_ALIAS and GRINO_KEY_PASSWORD to sign release builds.")
}
'''
    gradle.write_text(s)
else:
    raise SystemExit('Generated Android template is not Kotlin Gradle. Update signing configuration manually; no release build was attempted.')
root_gradle=mobile/'android/build.gradle.kts'
root_text=root_gradle.read_text()
if '// GrinoBeats: keep Android library compilation aligned' not in root_text:
    alignment='// GrinoBeats: keep Android library compilation aligned with the app SDK.\nsubprojects {\n    if (name != "app") {\n        afterEvaluate {\n            extensions.findByType(com.android.build.gradle.BaseExtension::class.java)\n                ?.compileSdkVersion(36)\n        }\n    }\n}\n\n'
    root_gradle.write_text(root_text.replace('subprojects {',alignment+'subprojects {',1))
plist=mobile/'ios/Runner/Info.plist'
with plist.open('rb') as f: info=plistlib.load(f)
info['CFBundleDisplayName']='GrinoBeats'
# Debug HTTP is allowed only via separate debug plist; release uses HTTPS by default.
with plist.open('wb') as f: plistlib.dump(info,f)
entitlements = mobile/'ios/Runner/Runner.entitlements'
with entitlements.open('wb') as f:
    plistlib.dump({'keychain-access-groups': ['$(AppIdentifierPrefix)com.grinomusic.grinobeats']}, f)
for flavor in ['Debug','Profile']:
    f=mobile/f'ios/Runner/Info-{flavor}.plist'
    debug_info=dict(info)
    debug_info['NSAppTransportSecurity']={'NSAllowsArbitraryLoads':True}
    with f.open('wb') as out: plistlib.dump(debug_info,out)
project=mobile/'ios/Runner.xcodeproj/project.pbxproj'
s=project.read_text()
# Flutter creates separate XCBuildConfiguration blocks for Debug, Profile and Release.
blocks=re.compile(r'(/\* (Debug|Profile) \*/ = \{\s*isa = XCBuildConfiguration;.*?buildSettings = \{)(.*?)(\n\s*\};\s*name = \2;)',re.S)
def debug_plist(match):
    body=match.group(3)
    if 'INFOPLIST_FILE = Runner/Info.plist;' in body:
        body=body.replace('INFOPLIST_FILE = Runner/Info.plist;',f'INFOPLIST_FILE = "Runner/Info-{match.group(2)}.plist";')
    return match.group(1)+body+match.group(4)
s=blocks.sub(debug_plist,s)
s=re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;', 'IPHONEOS_DEPLOYMENT_TARGET = 15.0;',s)
s=s.replace('INFOPLIST_FILE = ', 'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n                INFOPLIST_FILE = ') if 'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;' not in s else s
project.write_text(s)
# A locally generated icon is optional; copy consistent platform sizes when present.
try:
    from PIL import Image
    source=root/'assets/icon.png'
    if source.exists():
        image=Image.open(source).convert('RGB')
        for density,size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
            dest=mobile/f'android/app/src/main/res/mipmap-{density}/ic_launcher.png'
            dest.parent.mkdir(parents=True,exist_ok=True);image.resize((size,size)).save(dest)
        import json
        iconset=mobile/'ios/Runner/Assets.xcassets/AppIcon.appiconset'
        contents=json.loads((iconset/'Contents.json').read_text())
        for item in contents['images']:
            if item.get('filename') and item.get('size'):
                size=round(float(item['size'].split('x')[0])*float(item['scale'].rstrip('x')))
                image.resize((size,size)).save(iconset/item['filename'])
except ImportError:
    print('Pillow is unavailable; platform template icons remain. Install Pillow and rerun to apply GrinoBeats icons.')
if not configure_only: subprocess.run([flutter,'pub','get'],cwd=mobile,check=True)
print('Platform runners generated. Use HTTPS API_URL for release. Android release signing uses GRINO_* environment variables.')
