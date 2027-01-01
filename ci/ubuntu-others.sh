#!/bin/bash
# Other browsers on an Ubuntu PC whose browser is Chrome: snaps, Flatpaks and a copy of Chrome in the home folder. The kiosk must close all of them.
# Changes the whole machine, so only for a throwaway one. Usage: sudo CI=true JAVA_HOME=... bash ci/ubuntu-others.sh <kit folder>
[ "$CI" = true ] && [ "$(id -u)" = 0 ] && [ -d "$1" ] || { echo 'Only for a throwaway machine.'; exit 1; }
here=$(cd "$(dirname "$0")" && pwd); app=/opt/workshop-kiosk; school=/srv/school; kit=/media/stick/kit; failed=0; export PATH="$JAVA_HOME/bin:$PATH"
mkdir -p $school/launch "$kit"; cp -r "$1/." "$kit"; cp "$here/ubuntu/screen.sh" $school; echo '127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co' >> /etc/hosts
check() { local word=PASS; [ "$1" = 0 ] || { word=FAIL; failed=$((failed + 1)); }; echo "$word | $2 | $(tr -s '\n ' '  ' <<< "$3" | cut -c 1-500)"; }
within() { local end=$((SECONDS + $1)); shift; until "$@"; do [ $SECONDS -lt $end ] || return 1; sleep 0.5; done; }
sed -i -E '/^(XDG_|DBUS_)/d' /etc/environment   # GitHub's machines point every account to the folder of another one
useradd -m -s /bin/bash student; uid=$(id -u student); chown student $school/launch
as() { (cd /home/student && exec runuser -u student -- env -i HOME=/home/student USER=student LOGNAME=student PATH=/usr/local/bin:/usr/bin:/bin:/snap/bin XDG_RUNTIME_DIR=/run/user/$uid DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus DISPLAY=:5 XAUTHORITY=/run/user/$uid/screen-key "$@"); }

echo '--- installing'
snap list firefox > /dev/null 2>&1 || snap install firefox; for s in chromium brave opera; do snap install $s; done 2>&1 | grep -v '^$' | tail -n 6
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; flatpak install --system -y --noninteractive flathub org.mozilla.firefox com.google.Chrome com.brave.Browser org.chromium.Chromium 2>&1 | tail -n 3
cp -r /opt/google/chrome /home/student/my-chrome; chown -R student: /home/student/my-chrome
# <what it is>|<part of its path>|<how the student starts it>
list="Firefox snap|^/snap/firefox/|/snap/bin/firefox about:blank
Chromium snap|^/snap/chromium/|/snap/bin/chromium --no-first-run about:blank
Brave snap|^/snap/brave/|/snap/bin/brave --no-first-run about:blank
Opera snap|^/snap/opera/|/snap/bin/opera about:blank
Firefox Flatpak|^/app/.*firefox|flatpak run org.mozilla.firefox about:blank
Chrome Flatpak|^/app/extra/|flatpak run com.google.Chrome --no-first-run about:blank
Brave Flatpak|^/app/brave/|flatpak run com.brave.Browser --no-first-run about:blank
Chromium Flatpak|^/app/chromium/|flatpak run org.chromium.Chromium --no-first-run about:blank
Chrome copied to the home folder|^/home/student/my-chrome/|/home/student/my-chrome/chrome --no-sandbox --no-first-run about:blank
the Chrome of this PC|^/opt/google/chrome/|/usr/bin/google-chrome --no-first-run about:blank"
paths() { find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -user student -printf '%l\n' 2> /dev/null | sort -u | grep -E "$1" | grep -v -e crashpad -e crashhelper; }; gone() { [ -z "$(paths "$1")" ]; }; there() { ! gone "$1"; }
end() { for p in $(pgrep -u student); do readlink /proc/$p/exe 2> /dev/null | grep -qE "$1" && kill -9 "$p"; done 2> /dev/null; sleep 1; }
run() { echo "$1" > $school/launch/new; chown student $school/launch/new; mv $school/launch/new $school/launch/x.go; }; said() { grep -v '^$' $school/launch/out | tail -n 6; }

systemd-run -q --collect --unit=school-screen -p User=student -p PAMName=login -E XDG_SESSION_TYPE=x11 -E XDG_SESSION_CLASS=user -E XDG_SESSION_DESKTOP=ubuntu /bin/bash $school/screen.sh :5; sleep 5
echo '--- without the kiosk they run'
while IFS='|' read -r what path how; do run "$how" < /dev/null; within 40 there "$path"; sleep 5; there "$path"; check $? "without the kiosk: $what runs" "$(paths "$path" | head -n 2) $(said)"; end "$path"; done <<< "$list"

keytool -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore $school/key.p12 -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co > /dev/null 2>&1; chmod 644 $school/key.p12
java "$here/FakeSchool.java" $school > $school/s1 2>&1 & trap "kill $!" EXIT; within 30 grep -q ready $school/s1
export JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=$school/key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
mkdir -p "$kit/settings"; printf 'SUPABASE_URL=https://vlgrrsmjezjnoimmwash.supabase.co\nSUPABASE_PUBLISHABLE_KEY=sb_publishable_madeup\n' > "$kit/settings/school.properties"
bash "$kit/1-SET-UP-UBUNTU.sh" --no-questions --number 5 --browser chrome > $school/out 2>&1; check $? 'setup with Chrome' "$(tail -n 6 $school/out)"
kiosk_on() { paths "^$app/runtime/bin/java" | grep -q .; }; within 60 kiosk_on; check $? 'the kiosk runs, nobody has joined a class'
echo '--- with the kiosk they are closed'
while IFS='|' read -r what path how; do run "$how" < /dev/null; seen=no; for i in $(seq 400); do there "$path" && { seen=yes; break; }; sleep 0.05; done; sleep 12
    if [ "$what" = 'the Chrome of this PC' ]; then there "$path"; check $? "with the kiosk: $what stays open" "$(said)"; else [ $seen = yes ] && gone "$path"; check $? "with the kiosk: $what starts and is closed" "seen starting: $seen, left: $(paths "$path")"; fi; end "$path"; done <<< "$list"
[ $failed = 0 ] || { journalctl --no-pager -q _UID=$uid -n 40; journalctl --no-pager -q -n 40 -u 'workshop-kiosk*'; }
echo "$failed failed"; exit $failed
