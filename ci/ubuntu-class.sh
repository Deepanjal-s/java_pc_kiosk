#!/bin/bash
# A whole class on the Ubuntu kit with a made-up school: sign-in, pages, no internet, extension off, calls, removal. silent: the same PC without a window and without a sign-in.
# Changes the whole machine, so only for a throwaway one. Usage: sudo CI=true JAVA_HOME=... bash ci/ubuntu-class.sh <kit folder> <chrome|firefox> <visible|silent>
[ "$CI" = true ] && [ "$(id -u)" = 0 ] && [ -d "$1" ] && [[ $3 == visible || $3 == silent ]] || { echo 'Only for a throwaway machine.'; exit 1; }
here=$(cd "$(dirname "$0")" && pwd); B=$2 M=$3; app=/opt/workshop-kiosk; data=/etc/workshop-kiosk/LabControlStudentAgent queue=/etc/workshop-kiosk/LabControlStudentAgent/private/pending agent=workshop-kiosk-agent.service; school=/srv/school; kit=/media/stick/kit; failed=0; export PATH="$JAVA_HOME/bin:$PATH"
mkdir -p $school/drive "$kit"; cp -r "$1/." "$kit"; cp "$here"/ubuntu/{screen.sh,browser.cjs} $school; cp -r "$here/../node_modules" $school/ 2> /dev/null; cp "$(command -v Xvfb)" $school/Xorg; javac -d $school/classes "$here/ubuntu/Drive.java"
echo '127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co plants.test other.test blocked.test' >> /etc/hosts
check() { local word=PASS; [ "$1" = 0 ] || { word=FAIL; failed=$((failed + 1)); }; echo "$word | $B, $M: $2 | $(tr -s '\n ' '  ' <<< "$3" | cut -c 1-600)"; }
finish() { [ $failed = 0 ] || { echo '--- window'; cat $school/drive/window; echo '--- calls and events'; tail -n 15 $school/calls.txt; tail -n 5 $school/events.txt | cut -c 1-1500; journalctl --no-pager -q -n 40 -u 'workshop-kiosk*'; tail -n 20 $school/browser.log; }; echo "$failed failed"; exit $failed; }
within() { local end=$((SECONDS + $1)); shift; until "$@"; do [ $SECONDS -lt $end ] || return 1; sleep 0.5; done; }
sed -i -E '/^(XDG_|DBUS_)/d' /etc/environment   # GitHub's machines point every account to the folder of another one
useradd -m -s /bin/bash student; uid=$(id -u student); chown student $school/drive
as() { (cd /home/student && exec runuser -u student -- env -i HOME=/home/student USER=student LOGNAME=student PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/user/$uid DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus DISPLAY=:5 XAUTHORITY=/run/user/$uid/screen-key "$@"); }
kiosks() { find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -user student -lname "$app/runtime/bin/java*" 2> /dev/null | cut -d/ -f3; }
# The service of root, which does the work. The kiosks above are the session program of the student.
main() { systemctl show $agent -p MainPID --value; }; new_agent() { [ "$(main)" != "$1" ] && [ "$(main)" != 0 ] && curl -s -m 5 -o /dev/null http://127.0.0.1:48731/kiosk/policy; }
waiting() { grep -l "$1" -r $queue 2> /dev/null | wc -l; }; nothing_waits() { [ -z "$(find $queue -name '*.json')" ]; }
# The student ends the session program and, so that it stays away, the watchdog cannot start it for a while.
away() { chmod 644 $app/start.sh; as kill -9 $(kiosks); within 10 kiosk_off; }; home() { chmod 755 $app/start.sh; within 60 kiosk_on; }
# Another browser is opened by the student and must be killed (137), not just crash.
other_closed() { local e; as microsoft-edge --headless=new --no-sandbox --disable-gpu --remote-debugging-port=0 --no-first-run --user-data-dir=/home/student/edge-profile about:blank > $school/edge 2>&1 & e=$!; within 20 ended $e; wait $e; [ $? = 137 ]; }; ended() { ! kill -0 "$1" 2> /dev/null; }
kiosk_on() { [ -n "$(kiosks)" ]; }; kiosk_off() { ! kiosk_on; }
says() { grep -qE "$1" $school/drive/window 2> /dev/null; }; shown() { tr '\n' ' ' < $school/drive/window; }
do_() { rm -f $school/drive/window; echo "$*" > $school/drive/new; chown student $school/drive/new; mv $school/drive/new $school/drive/cmd; }
# All records so far, one JSON line each: kind and fields.
records() { jq -c '.p_events[] | {kind} + .fields' $school/events.txt 2> /dev/null; }
who=S-1; [ $M = visible ] || who='PC 4'
page() { records | jq -se --arg u "$1" --arg who "$who" 'any(.[]; .kind == "usage" and .page_url == $u and .student_id == $who and .class_code == "c1")' > /dev/null; }; titled() { records | jq -se --arg u "$1" --arg t "$2" 'any(.[]; .page_url == $u and (.page_title // "" | contains($t)))' > /dev/null; }
row() { records | jq -se "any(.[]; $1)" > /dev/null; }
sign_in() { rm -f $school/drive/window; systemd-run -q --collect --unit=school-screen -p User=student -p PAMName=login -E XDG_SESSION_TYPE="$1" -E XDG_SESSION_CLASS=user -E XDG_SESSION_DESKTOP=ubuntu /bin/bash $school/screen.sh :5; within 60 kiosk_on && { [ $M = silent ] || within 30 says 'TITLE .*PC 4'; }; }
signed_out() { [ -z "$(loginctl list-sessions --no-legend | awk '$3 == "student"')" ]; }; sign_out() { systemctl stop school-screen; within 60 signed_out && within 40 kiosk_off; }

case $B in
    chrome) exe=chrome.exe name='Google Chrome' window=google-chrome; order() { curl -s -m 40 -G "http://127.0.0.1:9333/$1" --data-urlencode "u=$2"; }
        start() { as env NODE_PATH=$school/node_modules node $school/browser.cjs /home/student/chrome-profile > $school/browser.log 2>&1 & within 40 up; }; up() { [ -n "$(order version)" ]; }
        visit() { order go "$1"; sleep 3; }; own() { find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -user student -lname '/opt/google/chrome/chrome*' 2> /dev/null; } ;;
    firefox) exe=firefox.exe name='Mozilla Firefox' window=firefox; start() { as $app/firefox.sh "${@:-about:blank}" > $school/browser.log 2>&1 & sleep 10; own | grep -q .; }
        visit() { as $app/firefox.sh "$1" >> $school/browser.log 2>&1; sleep 4; }; own() { find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -user student -lname "$app/firefox/firefox*" 2> /dev/null; } ;;
esac
open() { own | grep -q .; }; front() { as xdotool search --onlyvisible --class $window windowactivate %@ > /dev/null 2>&1; }; quit() { own | cut -d/ -f3 | xargs -r kill -9 2> /dev/null; sleep 2; }

keytool -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore $school/key.p12 -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co > /dev/null 2>&1; chmod 644 $school/key.p12
java "$here/ubuntu/Classroom.java" $school > $school/s1 2> $school/s2 & trap "kill $!" EXIT; within 30 grep -q ready $school/s1; check $? 'the made-up school runs' "$(cat $school/s2)"
grep -q ready $school/s1 || exit 1
trust="-Djavax.net.ssl.trustStore=$school/key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
mkdir -p /etc/systemd/system.conf.d; printf '[Manager]\nDefaultEnvironment="JAVA_TOOL_OPTIONS=%s -Xbootclasspath/a:%s -Djavax.accessibility.assistive_technologies=Drive"\n' "$trust" $school/classes > /etc/systemd/system.conf.d/90-school-test.conf; systemctl daemon-reexec
mkdir -p "$kit/settings"; printf 'SUPABASE_URL=https://vlgrrsmjezjnoimmwash.supabase.co\nSUPABASE_PUBLISHABLE_KEY=sb_publishable_madeup\n' > "$kit/settings/school.properties"
mode=(); [ $M = visible ] || { mode=(--mode silent --class-code 1a2b-3c4d); touch $school/class-not-started; }
JAVA_TOOL_OPTIONS=$trust bash "$kit/1-SET-UP-UBUNTU.sh" --no-questions --number 4 --browser $B "${mode[@]}" > $school/out 2>&1; check $? 'the setup registers PC 4' "$(tail -n 8 $school/out)"
find /home/student | sort > $school/home-before

calls() {   # the calls of 6 minutes with a page a minute
    within 60 nothing_waits; from=$(date +%s); for i in 1 2 3 4 5 6; do visit http://plants.test/minute$i > /dev/null; sleep $((from + i * 60 - $(date +%s))); done
    n=$(awk -v f=$from '$1 >= f' $school/calls.txt | wc -l); [ $n -le 13 ]; check $? 'a page a minute for 6 minutes: at most 13 calls (the plan of PR 43 has 75 an hour, 7.5 in 6 minutes, at most 12 by its times)' "$n calls: $(awk -v f=$from '$1 >= f {print $2}' $school/calls.txt | sort | uniq -c | xargs)"
    for i in 1 2 3 4 5 6; do within 60 page http://plants.test/minute$i || break; done; check $? 'all six pages arrived'
}
timed() { row ".kind == \"usage\" and .process_name == \"$exe\" and ((.usage_duration_seconds // \"0\") | tonumber) > 20"; }
offline() {   # no internet, and the service is killed too
    local n   # the silent part counts the joins in its own n
    iptables -I OUTPUT -d 127.0.0.1 -p tcp --dport 443 -j REJECT --reject-with tcp-reset; cut_=$(date +%s); for i in 1 2 3; do visit http://plants.test/offline$i > /dev/null; sleep 2; done; sleep 60
    n=$(waiting plants.test/offline); [ "$n" = 3 ] && ! grep -q offline $school/events.txt; check $? 'without internet the pages wait on the disk' "$n wait"
    p=$(main); kill -9 "$p"; within 60 new_agent "$p"; check $? 'an administrator kills the service: it is back within 60 seconds' "before $p, now $(main)"
    sleep 5; n=$(waiting plants.test/offline); [ "$n" = 3 ]; check $? 'the waiting pages are still there' "$n wait"
    back=$(date +%s); iptables -D OUTPUT -d 127.0.0.1 -p tcp --dport 443 -j REJECT --reject-with tcp-reset
    for i in 1 2 3; do within 80 page http://plants.test/offline$i || break; done; check $? 'with internet again they are sent' "$(records | grep -c offline) of 3"
    row "(.page_url // \"\" | contains(\"offline1\")) and (.timestamp / 1000) >= $((cut_ - 2)) and (.timestamp / 1000) < $((back - 50))"; check $? 'with the time when they were opened, not when they were sent' "$(records | grep offline1)"
    [ "$(records | grep -c offline)" = 3 ]; check $? 'and only once'
}
without_session() {   # the student ends the session program: only the time in each app is missing
    p=$(main); away; visit http://plants.test/away > /dev/null; within 75 page http://plants.test/away; check $? 'without the session program pages are still recorded' "$(records | tail -n 2)"
    other_closed; check $? 'and another browser is still closed' "$(tail -n 2 $school/edge)"
    kiosk_off && [ "$(main)" = "$p" ]; check $? 'the session program was away all the time, the service was not'; home; check $? 'the session program comes back'
}
removal() {
    echo '--- removal'
    quit; bash "$kit/9-REMOVE-UBUNTU.sh" --no-questions > $school/out 2>&1; [ $? = 0 ] && [ ! -e $app ] && [ ! -e /etc/workshop-kiosk ] && [ ! -e /run/workshop-kiosk ] && kiosk_off && [ "$(main)" = 0 ]; check $? 'the removal works' "$(cat $school/out)"
    extra=$(find /home/student | sort | comm -13 $school/home-before - | grep -E '\.kiosk|workshop'); [ -z "$extra" ]; check $? 'nothing of the kiosk stays in the home folder' "$extra"
    sign_out; finish
}

if [ $M = silent ]; then
    grep -q 'Class: 8 A\.' $school/out; check $? 'the setup finds the class before it has started'
    times() { cat $school/joined.txt 2> /dev/null | wc -l; }; joined() { [ "$(times)" -ge "$1" ]; }; asked() { [ "$(awk -v f=$1 '$1 > f && $2 == "kiosk_join_pc"' $school/calls.txt | wc -l)" -gt 0 ]; }
    # No window with the name of the kiosk, also no hidden one, and no visible one of its program.
    unseen() { local tree; tree=$(as xwininfo -root -tree) && [ -n "$(kiosks)" ] && ! grep -qiE 'Lab Control Student|workshop kiosk' <<< "$tree" && [ -z "$(for k in $(kiosks); do as xdotool search --onlyvisible --pid $k 2> /dev/null; done)" ]; }
    echo '--- before the class'
    sign_in x11; check $? 'the session program starts by itself' "$(journalctl --no-pager -q -n 5 -u workshop-kiosk)"
    sleep 15; unseen; check $? 'nothing of the kiosk is on the screen' "$(as xwininfo -root -tree | grep -v '^ *$' | tail -n 8)"
    start; check $? "$name opens and stays open" "$(tail -n 3 $school/browser.log)"
    [ $B = firefox ] || { p=$(order paired); [[ $p == *'The kiosk accepts it'* ]]; check $? 'the pairing code works on the options page' "$p"; }
    sleep 8; visit http://plants.test/early > /dev/null; sleep 60; ! grep -qs plants.test/early $school/events.txt && [ "$(waiting plants.test/early)" = 0 ] && ! joined 1; check $? 'the class has not started: the page is not recorded' "$(records | tail -n 2)"
    echo '--- the class'
    visit about:blank > /dev/null; rm $school/class-not-started; within 130 joined 1; check $? 'the teacher starts the class: the PC joins within 130 seconds' "$(tail -n 5 $school/calls.txt)"
    sleep 32; visit 'http://plants.test/leaf?part=2' > /dev/null; within 75 page 'http://plants.test/leaf?part=2'; check $? 'a page arrives with PC 4 and the class' "$(records | tail -n 2)"
    row '.page_url == "http://plants.test/leaf?part=2" and .student_name == "PC 4" and (.page_title // "" | contains("Page /leaf"))'; check $? 'and with its title'
    visit http://blocked.test/video > /dev/null; within 50 row '.kind == "activity" and .action == "BLOCKED" and .page_url == "http://blocked.test/video"' && ! grep -q '^blocked.test/video' $school/web.txt; check $? 'a blocked site does not open and is reported'
    other_closed; check $? 'another browser is closed' "$(tail -n 2 $school/edge)"
    unseen; check $? 'still nothing of the kiosk is on the screen'
    echo '--- calls to the server'; front; calls
    echo '--- time in front'; as xmessage made-up > /dev/null 2>&1 & sleep 2; as xdotool search --sync --onlyvisible --name xmessage windowactivate > /dev/null 2>&1; sleep 6; within 70 timed; check $? "the time in $name is measured on an X11 desktop" "$(records | grep "$exe" | tail -n 3)"; as pkill xmessage
    echo '--- no internet'; n=$(times); offline; within 130 joined $((n + 1)); check $? 'the PC is in the class again by itself' "$(tail -n 5 $school/calls.txt)"
    sleep 32; echo '--- the student ends the session program'; without_session; sleep 10; unseen; check $? 'and still shows nothing'
    echo '--- the end of the class, and the next one'
    n=$(times); from=$(date +%s); touch $school/class-over; within 330 asked $from; check $? 'the end of the class reaches the PC, it waits for the next one' "$(tail -n 5 $school/calls.txt)"
    visit http://plants.test/after-class > /dev/null; sleep 5; visit about:blank > /dev/null; rm $school/class-over; within 130 joined $((n + 1)); check $? 'the next class is joined within 130 seconds' "$(tail -n 5 $school/calls.txt)"
    sleep 32; visit http://plants.test/next-class > /dev/null; within 75 page http://plants.test/next-class; check $? 'and its pages are recorded'
    ! records | grep -qE 'plants.test/(early|after-class)'; check $? 'the pages outside a class never arrived' "$(records | grep -E 'early|after-class')"
    removal
fi

echo '--- sign-in'
sign_in x11; check $? 'the kiosk starts by itself' "$(shown)"
do_ pin S-1 9876543210 111111; within 15 says "Those details didn't work"; check $? 'a wrong class PIN is refused' "$(shown)"
do_ pin S-1 9876543210 246810; within 20 says 'Asha Test: Class active'; check $? 'admission number, phone and class PIN: in the class with the right name' "$(shown)"
start; check $? "$name opens and stays open, though the class blocks it by name" "$(tail -n 3 $school/browser.log)"
[ $B = firefox ] || { p=$(order paired); [[ $p == *'The kiosk accepts it'* ]]; check $? 'the pairing code works on the options page' "$p"; }
sleep 8
echo '--- pages'
visit 'http://plants.test/leaf?part=2'; visit 'http://plants.test/search?q=how+do+plants+grow'; visit 'http://plants.test/x?a=1&token=S3cretValue99'; visit 'https://en.wikipedia.org/w/index.php?search=how+do+plants+grow&ns0=1'; visit 'http://blocked.test/video'
sleep 3; ! grep -q '^blocked.test/video' $school/web.txt; check $? 'a blocked site does not open' "$(grep blocked $school/web.txt)"
within 75 page 'http://plants.test/leaf?part=2'; check $? 'a page arrives with its full address' "$(records | tail -n 3)"
titled 'http://plants.test/leaf?part=2' 'Page /leaf'; check $? 'and with its title'
page 'http://plants.test/search?q=how+do+plants+grow'; check $? 'the words of a search arrive'
page 'http://plants.test/x?a=1&token=removed' && ! grep -q S3cretValue99 $school/events.txt; check $? 'a token in the address is removed'
within 50 row '.page_url == "https://en.wikipedia.org/w/index.php?search=how+do+plants+grow&ns0=1" and (.page_title // "") != ""'; check $? 'a real search on wikipedia.org arrives with its title' "$(records | grep wikipedia)"
within 50 row '.kind == "activity" and .action == "BLOCKED" and .app_name == "blocked.test" and .page_url == "http://blocked.test/video"'; check $? 'a blocked site is reported'
[ "$(records | grep -c 'plants.test/leaf')" = 1 ]; check $? 'one page is one row' "$(records | grep plants.test/leaf)"
visit about:blank > /dev/null; [ $B = chrome ] && visit chrome://settings > /dev/null; [ $B = firefox ] && visit about:preferences; sleep 3; visit http://plants.test/after-settings; within 60 page http://plants.test/after-settings; ! records | grep -qE 'chrome://|about:'; check $? 'pages of the browser itself (settings) are not recorded, the next page is'

echo '--- private windows'
if [ $B = chrome ]; then
    r=$(order private http://plants.test/private); [ "$r" != opened ] && ! grep -q /private $school/web.txt; check $? 'an Incognito window does not open' "$r"
    r=$(order policy); [ "$r" = 'IncognitoModeAvailability BrowserGuestModeEnabled BrowserAddPersonEnabled' ]; check $? 'Chrome itself says that Incognito, guest and new profiles are off' "$r"
else
    as $app/firefox.sh --private-window http://plants.test/private >> $school/browser.log 2>&1; sleep 5; ! grep -q /private $school/web.txt; check $? 'a private window opens no page' "$(grep private $school/web.txt)"
    visit http://plants.test/still-here; within 60 page http://plants.test/still-here; check $? 'after that, pages are still recorded'
fi

echo '--- calls to the server'
calls

echo '--- the browser is only open'
front; sleep 230; ! says 'not being saved' && ! records | grep -q 'without the kiosk'; check $? 'nearly 4 minutes without a new page: no false warning' "$(shown)"
echo '--- time in front'
visit http://plants.test/time > /dev/null; as xdotool search --sync --onlyvisible --name 'Lab Control' windowactivate > /dev/null 2>&1; sleep 6; within 70 timed; check $? "the time in $name is measured on an X11 desktop" "$(records | grep "$exe" | tail -n 3)"

echo '--- no internet'
offline

echo '--- own password, after the service was killed'
out_of_class() { says 'TITLE .*PC 4' && ! says 'Class active'; }; within 60 out_of_class; check $? 'after a kill of the service the student has to sign in again' "$(shown)"
do_ set S-1 9876543210 246810 made-up-pass-1; within 20 says 'Asha Test: Class active'; check $? 'the student sets an own password' "$(shown)"
sleep 32; visit http://plants.test/own-password > /dev/null; within 75 page http://plants.test/own-password; check $? 'pages are recorded again'
echo '--- the student ends the session program'
without_session; rm -f $school/drive/window; within 30 says 'Asha Test: Class active'; check $? 'and the student is still in the class' "$(shown)"
p=$(main); as pkill -9 java; sleep 1; rm -f $school/drive/window; within 60 kiosk_on && within 30 says 'Asha Test: Class active' && [ "$(main)" = "$p" ]; check $? 'pkill: the window is back within 60 seconds, still in the class' "$(shown)"

echo '--- the extension is off'
if [ $B = chrome ]; then r=$(order off); [ "$r" = DISABLED ]; check $? 'the student switches the extension off' "$r"; else as $app/firefox/firefox --profile /home/student/.workshop-firefox --safe-mode > /dev/null 2>&1 & sleep 8; ! pgrep -u student -f -- --safe-mode > /dev/null; check $? 'Firefox in safe mode is closed'
    quit; as env MOZ_SAFE_MODE_RESTART=1 $app/firefox.sh http://plants.test/no-extension > /dev/null 2>&1 & sleep 5; fi; front
within 260 says 'Your pages are not being saved'; check $? 'the student sees the warning' "$(shown)"
within 75 row ".kind == \"activity\" and .app_name == \"$name without the kiosk extension\""; check $? 'the teacher gets a row about it' "$(records | grep without)"
if [ $B = chrome ]; then order on; else quit; start; fi; within 60 says 'Class active'; check $? 'with the extension on again the warning goes away' "$(shown)"

echo '--- sign out, and in again on a Wayland desktop'
quit; sign_out; check $? 'after signing out the kiosk is gone' "$(loginctl list-sessions --no-legend)"
as env XDG_SESSION_TYPE=x11 sleep 300 &   # a program left over from the first sign-in
sign_in wayland; check $? 'at the next sign-in it starts by itself' "$(shown)"
sleep 12; out_of_class; check $? 'the same account signed in again: nobody is in the class any more' "$(shown)"
do_ own S-1 wrong-pass; within 15 says "Those details didn't work"; check $? 'a wrong password is refused' "$(shown)"
do_ own S-1 made-up-pass-1; within 20 says 'Asha Test: Class active'; check $? 'sign-in with the own password, on Wayland' "$(shown)"; says 'not available on Wayland'; check $? 'the kiosk says that the time in front is missing there' "$(shown)"
from=$(($(date +%s) * 1000)); start; sleep 32; visit http://plants.test/wayland > /dev/null; within 75 page http://plants.test/wayland; check $? 'pages are recorded on Wayland'
row ".kind == \"usage\" and .process_name == \"$exe\" and .timestamp >= $from and .usage_duration_seconds == null"; check $? "$name shows up as opened, without a time" "$(records | grep "$exe" | tail -n 2)"
touch $school/class-over; within 200 says 'No active class'; check $? 'the end of the class reaches the PC' "$(shown)"

echo '--- tricks'
paused() { grep -q '^State:.*T' /proc/$(kiosks | head -1)/status; }; for i in 1 2 3; do as pkill -STOP java; paused; was=$?; [ $was = 0 ] && break; sleep 2; done; awake() { ! paused; }; [ $was = 0 ] && within 30 awake; check $? 'a paused session program goes on by itself' "paused before: $was"; ! grep -q '^State:.*T' /proc/$(main)/status; check $? 'the service cannot be paused'
as systemctl --user set-environment DISPLAY=:99; as pkill -9 java; sleep 1; within 60 kiosk_on && sleep 8 && kiosk_on && says 'TITLE .*PC 4'; check $? 'with a false screen in their services the kiosk still comes back' "$(journalctl --no-pager -q -n 5 -u workshop-kiosk)"
as systemctl --user set-environment DISPLAY=:5
printf '#!/bin/bash\n/usr/bin/loginctl "$@" | sed s/^State=active/State=online/\n' > /usr/local/bin/loginctl; chmod 755 /usr/local/bin/loginctl; within 30 kiosk_off; check $? 'when somebody else uses the PC, the kiosk of the first student ends'; [ -e /run/workshop-kiosk/at-screen ] && [ ! -s /run/workshop-kiosk/at-screen ]; check $? 'and nobody is written down as being at the screen'
rm /usr/local/bin/loginctl; within 30 kiosk_on; check $? 'and it is back when the first student returns'
quit; sign_out; rm -f $school/drive/window; sign_in tty; check $? 'a desktop started by hand from a text screen gets the kiosk too' "$(loginctl list-sessions --no-legend)"
removal
