#!/bin/zsh
# Builds Allaat for Android without Gradle, from the tools that come with
# Android Studio (aapt2, kotlinc, d8, apksigner) — no downloads. A test build,
# signed with the debug key; release builds (Google Play) will use Gradle.
#
#   ./build.sh            build out/allaat.apk
#   ./build.sh install    build and install on the connected phone
set -e
cd "${0:A:h}"
ROOT=..
SDK=~/Library/Android/sdk
BT=$SDK/build-tools/36.0.0
PLATFORM=$SDK/platforms/android-37.0/android.jar
AS="/Applications/Android Studio.app/Contents"
export JAVA_HOME="$AS/jbr/Contents/Home"
KOTLINC="$AS/plugins/Kotlin/kotlinc/bin/kotlinc"
STDLIB="$AS/plugins/Kotlin/kotlinc/lib/kotlin-stdlib.jar"
OUT=out
rm -rf $OUT && mkdir -p $OUT/res $OUT/classes $OUT/assets $OUT/dex

# Assets: the language file (stored uncompressed so it can be memory-mapped
# straight out of the APK), the street list and the emoji table.
cp $ROOT/build/kal.dfa $OUT/assets/
cp $ROOT/tools/streets/streets.txt $OUT/assets/
python3 -I - $ROOT/KalaallisutEngine/Sources/KalaallisutEngine/EmojiHintData.swift $OUT/assets/emoji-hints.tsv <<'EOF'
import sys, re, json
src = open(sys.argv[1], encoding='utf-8').read()
m = re.search(r'static let table = (".*?[^\\]")\n', src, re.S)
open(sys.argv[2], 'w', encoding='utf-8').write(json.loads(m.group(1)))
EOF

$BT/aapt2 compile --dir app/src/main/res -o $OUT/res/compiled.zip
$BT/aapt2 link -o $OUT/base.apk -I $PLATFORM --manifest app/src/main/AndroidManifest.xml \
  -A $OUT/assets -0 dfa --java $OUT/gen $OUT/res/compiled.zip

"$KOTLINC" -jvm-target 17 -nowarn -cp $PLATFORM -d $OUT/classes \
  engine/src/main/kotlin/com/allaat/engine/*.kt app/src/main/kotlin/com/allaat/app/*.kt $OUT/gen/com/allaat/app/R.java 2>&1 | grep -v '^warning' || true
"$JAVA_HOME/bin/javac" -nowarn -source 17 -target 17 -cp $PLATFORM -d $OUT/classes $OUT/gen/com/allaat/app/R.java 2>/dev/null

$BT/d8 --release --min-api 26 --lib $PLATFORM --output $OUT/dex $(find $OUT/classes -name '*.class') $STDLIB
cp $OUT/base.apk $OUT/unsigned.apk
(cd $OUT/dex && zip -q ../unsigned.apk classes*.dex)
$BT/zipalign -f -p 4 $OUT/unsigned.apk $OUT/aligned.apk

KS=~/.android/debug.keystore
[ -f $KS ] || "$JAVA_HOME/bin/keytool" -genkeypair -keystore $KS -storepass android -keypass android \
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
$BT/apksigner sign --ks $KS --ks-pass pass:android --key-pass pass:android --out $OUT/allaat.apk $OUT/aligned.apk
ls -la $OUT/allaat.apk

if [ "$1" = install ]; then
  $SDK/platform-tools/adb install -r $OUT/allaat.apk
fi
