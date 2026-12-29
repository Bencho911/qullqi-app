#!/usr/bin/env bash
# bash hacer.sh <paquete>…   arma <paquete>.apk
set -e
cd "$(dirname "$0")"
SDK="$LOCALAPPDATA/Android/Sdk"; BT="$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)"; PLAT="$(ls -d "$SDK"/platforms/android-3[5-9]* | sort -V | tail -1)/android.jar"
export JAVA_HOME="/c/Program Files/Android/Android Studio/jbr"; export PATH="$JAVA_HOME/bin:$PATH"
rm -rf obj && mkdir obj
javac -nowarn -source 11 -target 11 -classpath "$(cygpath -w "$PLAT")" -d obj src/falso/Avisar.java 2>&1 | grep -v "warning\|^Note" || true
java -cp "$(cygpath -w "$BT/lib/d8.jar")" com.android.tools.r8.D8 --min-api 28 --lib "$(cygpath -w "$PLAT")" --output obj obj/falso/*.class
for p in "$@"; do
  "$BT/aapt2.exe" link -o "obj/$p.apk" -I "$(cygpath -w "$PLAT")" --manifest AndroidManifest.xml --rename-manifest-package "$p"
  (cd obj && "$JAVA_HOME/bin/jar" uf "$p.apk" classes.dex)
  "$BT/zipalign.exe" -f 4 "obj/$p.apk" "$p.apk"
  java -jar "$(cygpath -w "$BT/lib/apksigner.jar")" sign --ks "$(cygpath -w ~/.android/debug.keystore)" --ks-pass pass:android "$p.apk"
  echo "listo $p.apk $(wc -c < "$p.apk") bytes"
done
rm -f *.idsig
