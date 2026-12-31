#!/bin/bash
# build.sh <kiosk source folder> <kit folder>: makes the kit for Ubuntu. Needs Maven and a Java 17 JDK.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")"); SRC=$(readlink -f "$1"); mkdir -p "$2"; KIT=$(readlink -f "$2"); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
[[ -n ${SKIP_BUILD:-} ]] || (cd "$SRC" && mvn -q -B package)
"${JAVA_HOME:?}/bin/jlink" --add-modules java.desktop,java.net.http,java.naming,java.management,java.sql,jdk.httpserver,jdk.crypto.ec,jdk.unsupported,jdk.charsets --strip-java-debug-attributes --no-man-pages --no-header-files --compress=2 --output "$W/runtime"
cp "$SRC/target/LabControlStudentAgent-1.0.0.jar" "$W/kiosk.jar"
mkdir -p "$KIT/ubuntu" "$KIT/settings"; tar -czf "$KIT/ubuntu/program.tar.gz" -C "$W" runtime kiosk.jar
rm -rf "$KIT/edge-extension"; cp -r "$SRC/browser-extension" "$KIT/edge-extension"
cp "$HERE"/{setup,remove,watch}.sh "$KIT/ubuntu/"; cp "$HERE"/{1-SET-UP-UBUNTU,9-REMOVE-UBUNTU}.sh "$KIT/"
(cd "$KIT" && find ubuntu edge-extension -type f ! -name checksums.txt | sort | xargs -d '\n' sha256sum > "$W/sums" && mv "$W/sums" ubuntu/checksums.txt)
