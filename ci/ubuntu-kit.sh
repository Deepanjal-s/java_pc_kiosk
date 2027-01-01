#!/bin/bash
# Tests the Ubuntu kit with made-up settings. It changes the whole machine, so only for a throwaway one.
# No login; the class service is not reachable from here. Usage: sudo CI=true JAVA_HOME=... bash ci/ubuntu-kit.sh <kit folder>
[ "$CI" = true ] && [ "$(id -u)" = 0 ] && [ -d "$1" ] || { echo 'Only for a throwaway machine: sudo CI=true JAVA_HOME=... bash ci/ubuntu-kit.sh <kit folder>'; exit 1; }
here=$(cd "$(dirname "$0")" && pwd); app=/opt/workshop-kiosk; data=/etc/workshop-kiosk/LabControlStudentAgent; service=workshop-kiosk.service agent=workshop-kiosk-agent.service
school=/srv/school; kit='/media/USB stick/kit'; bridge=http://127.0.0.1:48731/kiosk/policy; failed=0; export PATH="$JAVA_HOME/bin:$PATH"
mkdir -p "$school" "$kit"; cp -r "$1/." "$kit"; cp "$here/ubuntu/screen.sh" "$school"; echo '127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co' >> /etc/hosts

check() { local word=PASS; [ "$1" = 0 ] || { word=FAIL; failed=$((failed + 1)); }; echo "$word | $2 | $(sed 's/\x1b\[[0-9]*m//g' <<< "$3" | tr -s '\n ' '  ' | cut -c 1-700)"; }
finish() {
    [ $failed = 0 ] || { echo '--- last lines of the watchdog and of the student'; journalctl --no-pager -q -n 40 -u $service -u $agent; journalctl --no-pager -q -n 40 _UID=$uid; }
    echo "$failed failed"; exit $failed
}
within() { local end=$((SECONDS + $1)); shift; until "$@"; do [ $SECONDS -lt $end ] || return 1; sleep 0.5; done; }
setup() { timeout 180 bash "$kit/1-SET-UP-UBUNTU.sh" --no-questions "$@" > "$school/out" 2>&1 < /dev/null; code=$?; text=$(< "$school/out"); }
remove() { timeout 180 bash "$kit/9-REMOVE-UBUNTU.sh" --no-questions > "$school/out" 2>&1 < /dev/null; code=$?; text=$(< "$school/out"); }
settings() { mkdir -p "$kit/settings"; printf '# one file for all PCs\nSUPABASE_URL=%s\nSUPABASE_PUBLISHABLE_KEY=%s\n%s\n' "$1" "$2" "$3" > "$kit/settings/school.properties"; }
refused() { local what=$1 words=$2; shift 2; setup "$@"; [ $code = 1 ] && [[ $text == *"$words"* && $text == *STOP:* ]] && [ ! -e $app ] && [ ! -e $data ]; check $? "$what" "$text"; }
pcs() { grep -v 'another computer' "$school/pcs.txt"; }
answer() { curl -s -m 5 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $1" $bridge; }
reached() { [ "$(answer "$pairing")" = 200 ]; }

dev=https://vlgrrsmjezjnoimmwash.supabase.co; madeup=sb_publishable_madeup
# A student account without administrator rights.
useradd -m -s /bin/bash student; uid=$(id -u student)
as() { (cd /home/student && exec runuser -u student -- env -i HOME=/home/student USER=student LOGNAME=student PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/user/$uid "$@"); }
as sudo -n true 2> /dev/null; [ $? != 0 ]; check $? 'the made-up student has no administrator rights'
# Programs of the student, found by the file they run. An updated program has "(deleted)" behind its name.
running() { find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -user student -lname "$1" 2> /dev/null | cut -d/ -f3; }
kiosks() { running "$app/runtime/bin/java*"; }
# The service of root, and whether it is still the same one, awake and answering.
main() { systemctl show "${1:-$service}" -p MainPID --value; }
unharmed() { [ "$1" != 0 ] && [ "$(main $agent)" = "$1" ] && ! grep -q '^State:.*[Tt] (' "/proc/$1/status" && systemctl is-enabled -q $agent && reached; }
at_screen() { cat /run/workshop-kiosk/at-screen 2> /dev/null; }; somebody() { [[ $(at_screen) =~ ^[^\ ]+\ $uid\ student$ ]]; }; nobody() { [ -e /run/workshop-kiosk/at-screen ] && [ -z "$(at_screen)" ]; }
kiosk_on() { [ -n "$(kiosks)" ]; }; kiosk_off() { ! kiosk_on; }
file_of() { case $1 in chrome) echo '*/chrome';; edge) echo '*/msedge';; firefox) echo '/[!o]*/firefox*';; workshop) echo "$app/firefox/firefox*";; esac; }   # the kit's own Firefox is under /opt
open() { [ -n "$(running "$(file_of "$1")")" ]; }; ended() { ! kill -0 "$@" 2> /dev/null; }
browse() {
    local folder; folder=$(as mktemp -d /home/student/profile-XXXXXX); local more=(--headless=new --no-sandbox --disable-gpu --remote-debugging-port=0 --no-first-run "--user-data-dir=$folder" about:blank)
    case $1 in chrome) as google-chrome "${more[@]}" ;; edge) as microsoft-edge "${more[@]}" ;; firefox) as firefox --headless --no-remote --profile "$folder" about:blank ;; workshop) as $app/firefox.sh --headless --no-remote --profile "$folder" about:blank ;; esac > "$school/$1" 2>&1 &
}
# Opens all three browsers as the student. The named ones must stay open, the others must be killed (137), not just crash.
only() {   # <what> [browser that stays open...]
    local what=$1 b end; declare -A pid; shift; local all="chrome edge firefox"; [[ " $* " == *" workshop "* ]] && all+=" workshop"; for b in $all; do browse $b; pid[$b]=$!; done; sleep "${stay:-8}"
    for b in $all; do
        if [[ " $* " == *" $b "* ]]; then ! ended ${pid[$b]} && open $b; check $? "$what: $b stays open" "$(tail -n 2 "$school/$b")"
        else end=open; within 15 ended ${pid[$b]} && { wait ${pid[$b]}; end=$?; }; [ $end = 137 ] && ! open $b; check $? "$what: $b is closed" "end: $end"; fi
        running "$(file_of $b)" | xargs -r kill -9 2> /dev/null
    done 2> /dev/null
}

only 'without the kiosk' chrome edge firefox
# The school has some browser rules of its own. They must be the same after the removal.
mkdir -p /etc/opt/{chrome,edge}/policies/managed /etc/firefox/policies
echo '{"HomepageLocation": "http://school.test"}' | tee /etc/opt/chrome/policies/managed/school.json > /etc/opt/edge/policies/managed/school.json
[ -e /etc/firefox/policies/policies.json ] || echo '{"policies": {"DisableTelemetry": true}}' > /etc/firefox/policies/policies.json
rules() { find /etc/opt /etc/firefox /usr/lib/firefox/distribution -type f -exec sha256sum {} + 2> /dev/null | sort -k2; }
rules_before=$(rules)
rules_of() {
    case $1 in
        chrome) jq -s add /etc/opt/chrome/policies/managed/*.json | jq -e '.IncognitoModeAvailability == 1 and .BrowserGuestModeEnabled == false' ;;
        edge) jq -s add /etc/opt/edge/policies/managed/*.json | jq -e '.InPrivateModeAvailability == 1 and .BrowserGuestModeEnabled == false' ;;
        firefox) [ ! -e /etc/firefox/policies/policies.json ] && jq -e '.policies.DisablePrivateBrowsing == true' $app/firefox/distribution/policies.json ;;
    esac > /dev/null 2>&1
}

settings https://someoneelse.supabase.co $madeup; refused 'another project is refused' 'is not PVN Hostel' --number 2
settings $dev PLACEHOLDER-KEY; refused 'unfinished settings are refused' 'is not finished' --number 2
settings $dev sb_secret_madeup; refused 'a secret key is refused' 'is not finished' --number 2
settings $dev $madeup SUPABASE_KIOSK_PASSWORD=x; refused 'a kit with a login is refused' 'Remove the other lines' --number 2
settings $dev $madeup; refused 'no number is refused' 'Type the number'
refused 'an unknown mode is refused' 'visible or silent' --number 2 --mode loud
refused 'silent without a class code is refused' 'has 8 characters' --number 2 --mode silent
refused 'a wrong form of the class code is refused' 'has 8 characters' --number 2 --mode silent --class-code 1A2B3C4G
cp "$kit/edge-extension/options.js" "$school/options.js"; echo ' ' >> "$kit/edge-extension/options.js"; refused 'damaged stick is noticed' damaged --number 2; cp "$school/options.js" "$kit/edge-extension/options.js"
mv "$kit/ubuntu/watch.sh" "$school/watch.sh"; refused 'a missing file is noticed' damaged --number 2; mv "$school/watch.sh" "$kit/ubuntu/watch.sh"
as bash "$kit/1-SET-UP-UBUNTU.sh" --no-questions --number 2 > "$school/out" 2>&1 < /dev/null; [ $? = 1 ] && [ ! -e $app ]; check $? 'without sudo the setup stops' "$(< "$school/out")"
[ "$(rules)" = "$rules_before" ]; check $? 'a refused setup changes no browser rules'
setup --number 2 --browser edge; [ $code = 1 ] && [[ $text == *'No connection to the server'* ]]; check $? 'without the server: clear message, and the PC id could be read' "$text"

# The stand-in for the school's server. The kiosk trusts it only through this test's certificate.
keytool -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore $school/key.p12 -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co > /dev/null 2>&1; chmod 644 $school/key.p12
java "$here/FakeSchool.java" $school > $school/s1 2> $school/s2 & trap "kill $!" EXIT; within 30 grep -q ready $school/s1; check $? 'the stand-in for the server runs' "$(< $school/s2)"
export JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=$school/key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
mkdir -p /etc/systemd/system.conf.d; printf '[Manager]\nDefaultEnvironment="JAVA_TOOL_OPTIONS=%s"\n' "$JAVA_TOOL_OPTIONS" > /etc/systemd/system.conf.d/90-school-test.conf; systemctl daemon-reexec   # for the kiosk
setup --number 7 --browser edge; [ $code = 1 ] && [[ $text == *'already registered from another computer'* ]] && [ ! -e $data/pc.properties ]; check $? 'a number of another computer is refused' "$text"
# A record of the older kiosk waits in the home folder.
old_wait=/home/student/.kiosk/pending/madeup; as mkdir -p $old_wait; as sh -c "echo '{}' > $old_wait/x.json"
setup --number 2 --browser edge; [[ $text == *'1 records of the older kiosk'*'will not send them'* ]]; check $? 'the setup says how many records of the older kiosk wait' "$text"
[ $code = 0 ] && [[ $text == *'DONE. Registered. This is PC 2.'*'Mode: visible'* ]]; check $? 'setup works with only a number' "$text"; [ $code = 0 ] || finish; first=$(pcs)
pairing=$(cat $data/pairing-code.txt); key=$(sed -n 's/^PC_KEY=//p' $data/pc.properties)
[[ $pairing =~ ^[A-Za-z0-9_-]{43}$ && $key =~ ^[0-9a-f]{64}$ ]]; check $? 'pairing code and own key are made'
[ -n "$key" ] && [ -n "$pairing" ] && [[ $text != *"$key"* && $text != *"$pairing"* ]]; check $? 'neither is on the screen'
setup; [ $code = 0 ] && [[ $text == *'This is PC 2.'* ]] && [ "$(cat $data/pairing-code.txt)" = "$pairing" ]; check $? 'second setup keeps the number and the pairing code' "browser: $(cat $data/browser.txt) $([ $code = 0 ] || echo "$text")"
[ "$(pcs | wc -l)" = 1 ] && [ "$(pcs | cut -d' ' -f2)" = "$(cut -d' ' -f2 <<< "$first")" ]; check $? 'still one PC, with the same id'
# The silent mode: first a code the school does not know, then the right one typed in, like an administrator does.
menu=/usr/share/applications/workshop-kiosk; mode_is() { [ "$(cat $data/mode.properties)" = "$1" ]; }
mode_is MODE=visible && [ -e $menu.desktop ] && [ -e $menu-code.desktop ]; check $? 'without a wish the mode is visible, with both icons' "$(cat $data/mode.properties)"
setup --mode silent --class-code ffffffff; [ $code = 1 ] && [[ $text == *'The kiosk is installed, but'*'class code is not right'*'run this again'* ]]; check $? 'a class code the school does not know: clear message' "$text"
timeout 180 bash "$kit/1-SET-UP-UBUNTU.sh" <<< $'\n2\n1a2b-3c 4d' > "$school/out" 2>&1; code=$?; text=$(< "$school/out")
[ $code = 0 ] && [[ $text == *'This is PC 2.'*'Mode: silent'*'Class: 8 A.'* ]] && mode_is $'MODE=silent\nCLASS_CODE=1A2B3C4D'; check $? 'silent mode, typed in: number kept, class found' "$text"
[ ! -e $menu.desktop ] && [ -e $menu-code.desktop ]; check $? 'silent: only the icon for the pairing code'
setup; [ $code = 0 ] && [[ $text == *'Class: 8 A.'* ]] && mode_is $'MODE=silent\nCLASS_CODE=1A2B3C4D'; check $? 'another setup keeps the silent mode and the class code' "$text"
setup --mode visible; [ $code = 0 ] && mode_is MODE=visible && [ -e $menu.desktop ] && [ "$(cat $data/pairing-code.txt)" = "$pairing" ] && [ "$(pcs | wc -l)" = 1 ]; check $? 'and back to visible' "$text"
rules_of edge; check $? 'Edge opens no InPrivate and no guest windows'
systemctl is-active -q $service && systemctl is-enabled -q $service; check $? 'the watchdog runs and starts with the PC' "$(systemctl show $service -p ActiveState -p UnitFileState -p User)"

within 30 reached; check $? 'the service answers before anybody has signed in' "$(answer "$pairing")"
p=$(main $agent); [ "$(stat -c %U "/proc/$p")" = root ] && grep -q "/system.slice/$agent\$" "/proc/$p/cgroup" && systemctl is-enabled -q $agent; check $? 'the service runs as root, as a part of the system, and starts with the PC' "$(cat "/proc/$p/cgroup")"
within 20 nobody; check $? 'the watchdog writes down that nobody is at the screen' "$(at_screen)"
systemctl stop $service; systemctl stop $agent; as python3 -m http.server 48731 --bind 127.0.0.1 > /dev/null 2>&1 & sleep 2; systemctl start $service; within 60 reached; check $? 'a program of the student on the port of the kiosk has to go' "$(ss -Hltnp 'sport = :48731')"
as bash -c 'exec 9<> /dev/tcp/127.0.0.1/48731; printf "GET /kio" >&9; sleep 60' & sleep 1; within 20 reached; check $? 'half a question from a program of the student does not block the service for long'

# What the student can do with the files and the service.
changeable=$(as find $app /etc/workshop-kiosk /run/workshop-kiosk /etc/opt /etc/firefox "$(systemctl show $service -p FragmentPath --value)" "$(systemctl show $agent -p FragmentPath --value)" -writable 2> /dev/null); [ -z "$changeable" ]; check $? 'the student can change no file of the kiosk and no browser rules' "$changeable"
as sh -c "echo x >> $data/always-blocked.txt" 2> /dev/null; [ $? != 0 ] && [ "$(as cat $data/pairing-code.txt)" = "$pairing" ]; check $? 'but the student can read the pairing code'
secrets=; for f in private private/pending pc.properties mode.properties supabase.local.properties; do as ls $data/$f/ > /dev/null 2>&1 && secrets+=" $f"; as cat $data/$f > /dev/null 2>&1 && secrets+=" $f"; done; as sh -c "echo MODE=visible > $data/mode.properties; mv $data/mode.properties $data/x; rm -f $data/mode.properties" 2> /dev/null
[ -z "$secrets" ] && mode_is MODE=visible && [ "$(stat -c '%U %a' $data/private $data/pc.properties $data/mode.properties | xargs)" = 'root 700 root 600 root 600' ]; check $? 'the student can not read the waiting records, the key of the PC and the mode, nor change the mode' "$secrets $(stat -c '%n %U %a' $data/*)"
watch=$(main); worked=
for a in stop disable mask kill; do as systemctl --no-ask-password $a $service > /dev/null 2>&1 && worked+=" $a"; done; as kill -9 "$watch" 2> /dev/null && worked+=' kill -9'
[ -z "$worked" ] && [ "$(main)" = "$watch" ] && systemctl is-active -q $service && systemctl is-enabled -q $service; check $? 'the student cannot stop the watchdog' "worked:$worked"
kill -9 "$watch"; new_watch() { [ "$(main)" != "$watch" ] && [ "$(main)" != 0 ]; }; within 60 new_watch; check $? 'a stopped watchdog is started again by the system'

# A real sign-in of the student, twice: the second one stands for the restart.
sessions() { loginctl list-sessions --no-legend | awk '$3 == "student" { print $1 }'; }
graphical() { local s; for s in $(sessions); do loginctl show-session "$s" -p Type -p Class -p Active -p State -p Remote | xargs; done; }
signed_in() { local s; s=$(graphical); [[ $s == *Type=x11* && $s == *Class=user* && $s == *Active=yes* && $s == *State=active* ]]; }; signed_out() { [ -z "$(sessions)" ]; }
sign_in() { systemd-run -q --collect --unit=school-screen -p User=student -p PAMName=login -E XDG_SESSION_TYPE=x11 -E XDG_SESSION_CLASS=user -E XDG_SESSION_DESKTOP=ubuntu /bin/bash $school/screen.sh :5; within 20 signed_in; }
sign_out() { systemctl stop school-screen; within 40 signed_out && within 40 kiosk_off; }
window() { as DISPLAY=:5 XAUTHORITY=/run/user/$uid/screen-key xwininfo -root -tree 2> /dev/null | grep -q 'Lab Control Student Kiosk - PC 2'; }
seen() { [ "$(tail -n 1 $school/seen.txt 2> /dev/null)" = true ]; }
back() {   # <what> <how>: the student ends the kiosk, and it is measured how long it stays away
    local old gone=no start; old=$(kiosks); [ -n "$old" ] || { check 1 "$1" 'no kiosk was running'; return; }
    as kill -9 $old 2> $school/end
    within 10 ended $old && gone=yes; start=$SECONDS
    [ $gone = yes ] && within 60 kiosk_on; check $? "$1" "gone=$gone, back after $((SECONDS - start)) s $(< $school/end)"
}
for round in 'first sign-in' 'sign-in after a restart'; do
    sign_in; check $? "$round: the student has a real graphical session" "$(graphical)"
    within 60 kiosk_on; check $? "$round: the kiosk starts by itself for a student without administrator rights"; within 20 somebody && [ "$(stat -c '%U %a' /run/workshop-kiosk /run/workshop-kiosk/at-screen | xargs)" = 'root 755 root 644' ]; check $? "$round: the watchdog writes down that the student is at the screen" "$(at_screen)"
    within 30 window; check $? "$round: its window, with PC 2, is on the screen of the student"
    within 30 reached; check $? "$round: the extension can reach the kiosk with the pairing code" "$(answer "$pairing")"
    only "$round, nobody has joined a class" edge
    if [ "$round" = 'first sign-in' ]; then
        [ "$(answer wrong)" = 401 ]; check $? 'a wrong code is refused' "$(answer wrong)"
        within 30 seen; check $? 'the running kiosk tells the server that PC 2 is on'
        back 'the student kills the kiosk, it comes back within 60 seconds' kill
        old=$(kiosks); unit=$(sed 's|.*/||;1q' "/proc/$old/cgroup"); for a in stop kill; do as systemctl --user $a "$unit"; as systemctl --no-ask-password $a "$unit"; done > /dev/null 2>&1
        sleep 3; [ -n "$old" ] && [ "$(kiosks)" = "$old" ]; check $? 'the student cannot stop the kiosk through the services' "$unit"
        # Everything a student can try on the service of root. What pkill does to the session program does not count.
        p=$(main $agent); worked=; as kill -9 "$p" 2> /dev/null && worked+=' kill -9'; as kill -STOP "$p" 2> /dev/null && worked+=' kill -STOP'; as pkill -STOP java; as pkill -9 java
        for a in stop kill disable mask; do as systemctl --no-ask-password $a $agent > /dev/null 2>&1 && worked+=" $a"; as systemctl --user $a $agent > /dev/null 2>&1; done; rm -rf /home/student/.config/systemd/user/$agent
        sleep 5; [ -z "$worked" ] && unharmed "$p"; check $? 'the student cannot end, pause or switch off the service' "worked:$worked, before $p, now $(main $agent)"
        within 60 kiosk_on; check $? 'and the session program is back'
        # The watchdog cannot start the session program for a while.
        chmod 644 $app/start.sh; as kill -9 $(kiosks); within 10 kiosk_off; check $? 'the session program is away'; only 'while the session program is away' edge; kiosk_off && unharmed "$p"; check $? 'it was away all the time, the service was not'
        chmod 755 $app/start.sh; within 60 kiosk_on; check $? 'the session program is back'
        kill -9 "$p"; new_agent() { [ "$(main $agent)" != "$p" ] && reached; }; within 60 new_agent; check $? 'when an administrator kills the service, it is back within 60 seconds'
        sleep 15; [ "$(kiosks | wc -l)" = 1 ]; check $? 'only one kiosk runs afterwards' "$(kiosks)"
        only 'after it came back' edge
        old=$(kiosks); setup --number 2 --browser edge; new_kiosk() { [ -n "$(kiosks)" ] && [ "$(kiosks)" != "$old" ]; }; [ $code = 0 ] && within 60 new_kiosk; check $? 'setup closes a running kiosk by itself, and it comes back' "$([ $code = 0 ] || echo "$text")"
    fi
    [ "$round" = 'first sign-in' ] && { sign_out; check $? "$round: signed out, the kiosk is gone from the session" "$(graphical)"; within 20 nobody && unharmed "$(main $agent)"; check $? "$round: nobody is at the screen, the service goes on" "$(at_screen)"; }
done
[ -z "$(find $data/private/pending -name '*.json')" ]; check $? 'closing without a class makes no records to send'

# The removal while the student is signed in. One made-up record waits at the service and one of the older kiosk in the home folder.
mkdir -p $data/private/pending/madeup; echo '{}' > $data/private/pending/madeup/x.json; remove
[[ $text == *'2 records of this PC '*' not sent yet'*'1 of them'* ]] && [ -e $old_wait/x.json ]; check $? 'the removal says how many records wait' "$text"
left() { find /run /tmp /var/tmp -maxdepth 1 -iname '*workshop*kiosk*' 2> /dev/null; find /opt /etc /usr/local /usr/share/applications /usr/local/share/applications /etc/apparmor.d /var/lib /home/student /run/systemd -iname '*workshop*kiosk*' -not -path '/run/systemd/propagate/*' 2> /dev/null; systemctl cat $service $agent 2> /dev/null; find /proc -maxdepth 2 -path '/proc/[0-9]*/exe' -lname "$app/runtime/*" 2> /dev/null; }
[ $code = 0 ] && [ -z "$(left)" ]; check $? 'remove takes everything away' "$(left)"
[ "$(rules)" = "$rules_before" ]; check $? 'the browsers have their old rules again' "$(diff <(echo "$rules_before") <(rules))"
stay=70 only 'a minute after the removal' chrome edge firefox; [ -z "$(left)" ]; check $? 'a minute after the removal nothing has come back' "$(left)"
# PCs with another browser, set up while the student is signed in.
for b in chrome firefox; do
    setup --number 2 --browser $b; [ $code = 0 ] && [ "$(pcs | wc -l)" = 1 ] && [ "$(pcs | cut -d' ' -f2)" = "$(cut -d' ' -f2 <<< "$first")" ] && [ "$(pcs | cut -d' ' -f3)" != "$(cut -d' ' -f3 <<< "$first")" ]; check $? "with $b, removed and installed again: the same PC 2, with a new key" "$([ $code = 0 ] || echo "$text")"; [ $code = 0 ] || continue
    pairing=$(cat $data/pairing-code.txt); within 60 kiosk_on && within 30 reached; check $? "with $b: the kiosk starts in the open session"
    only "with $b" ${b/firefox/workshop}
    if [ $b = firefox ]; then
        browse workshop; loaded() { cat /home/student/.workshop-firefox/extensions.json 2> /dev/null | jq -se 'any(.[].addons[]; .id == "kiosk@pragament.local" and .active)' > /dev/null; }
        within 30 loaded; check $? "with firefox: the extension is in it and switched on"; running "$(file_of workshop)" | xargs -r kill -9 2> /dev/null
        for p in firefox firefox_firefox workshop-firefox; do grep -q "^Exec=$app/firefox.sh" /usr/local/share/applications/$p.desktop || break; done; check $? 'with firefox: the icons open the Firefox of the kit'
    fi
    if [ $b = firefox ]; then   # the last check in this session, a desktop may not recover from it
        p=$(main $agent); as systemctl --user exit > /dev/null 2>&1; sleep 10; old=$(kiosks); [ -n "$old" ] && as kill -9 $old; within 10 ended $old; start=$SECONDS; within 60 kiosk_on; back=$?; unharmed "$p"; check $? 'the student ends all their services: the service of root does not notice' "before $p, now $(main $agent)"
        check $back $? 'the student ends all their services and the kiosk, it still comes back within 60 seconds' "after $((SECONDS - start)) s"
    fi
    rules_of $b; check $? "with $b: no private and no guest windows"
    remove; [ $code = 0 ] && [ -z "$(left)" ] && [ "$(rules)" = "$rules_before" ]; check $? "with $b: remove takes everything away" "$text $(diff <(echo "$rules_before") <(rules))"
done
sign_out; finish
