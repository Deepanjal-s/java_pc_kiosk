#!/bin/bash
# Sets up one Ubuntu lab PC: installs the kiosk and registers the PC with its number. Run with sudo.
# The kit holds no login. The key the PC makes for itself is never shown.
umask 022; export LC_ALL=C.UTF-8 PATH=/usr/sbin:/usr/bin:/sbin:/bin
KIT=$(dirname "$(dirname "$(readlink -f "$0")")"); T=/opt/workshop-kiosk; E=/etc/workshop-kiosk; D=$E/LabControlStudentAgent; UNIT=/etc/systemd/system/workshop-kiosk.service
NUMBER= QUIET= BROWSER= THAWED=
while (($#)); do case $1 in --number) NUMBER=$2; shift;; --no-questions) QUIET=1;; --browser) BROWSER=$2; shift;; --thawed) THAWED=1;; *) echo "Unknown option $1"; exit 1;; esac; shift; done
stop() {
    [[ -e $UNIT && -e $T/watch.sh ]] && systemctl start workshop-kiosk 2>/dev/null   # the watchdog of an earlier setup goes on
    printf '\n\e[31mSTOP: %s\e[0m\n' "$1"; exit 1
}
note() { printf '\e[33m%s\e[0m\n' "$1"; }
trap 'stop "Line $LINENO did not work. Take a photo of this window and call Deepanjal."' ERR
[[ $EUID == 0 ]] || { echo 'STOP: Please type: sudo bash 1-SET-UP-UBUNTU.sh'; exit 1; }
[[ $(uname -m) == x86_64 ]] || stop 'The kiosk needs a 64-bit PC (x86_64). Use another PC.'
[[ -d /run/systemd/system ]] || stop 'This Linux has no systemd. Use another PC.'
. /etc/os-release; [[ " $ID ${ID_LIKE:-} " == *" ubuntu "* ]] || note "This is $PRETTY_NAME. The kit was tested only on Ubuntu."
(($(df --output=avail -k /opt | tail -1) > 800000)) || stop 'Less than 800 MB are free. Free some space first.'
if [[ $(findmnt -no FSTYPE /) == overlay && ! $THAWED ]]; then stop 'This PC undoes all changes at a restart. Switch that off first, restart, and run this again. Nothing was changed.'; fi
# An administrator can end every block, so students need a standard account. Nothing is changed here.
admins=$(getent group sudo admin | cut -d: -f4 | tr ',' '\n' | grep -vx "${SUDO_USER:-root}" | sort -u | paste -sd, | sed 's/,/, /g' || true)
[[ ! $admins ]] || note "ATTENTION: these accounts are administrators: $admins. If students use one of them, they can switch the kiosk off."
[[ ! ${SUDO_USER:-} || $SUDO_USER == root ]] || note "ATTENTION: $SUDO_USER is an administrator. Students need another, standard account."
(cd "$KIT" && sha256sum --status --strict -c ubuntu/checksums.txt) || stop 'A file on the USB stick is damaged or missing. Copy the kit again.'

S="$KIT/settings/school.properties"; [[ -f $S ]] || stop 'The file settings/school.properties is missing on the USB stick.'
lines=$(sed 's/^\xEF\xBB\xBF//; s/\r$//' "$S" | grep -vE '^[[:space:]]*(#|$)' || true)
value() { sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p" <<< "$lines" | tail -1; }
url=$(value SUPABASE_URL); key=$(value SUPABASE_PUBLISHABLE_KEY)
[[ $url$key != *PLACEHOLDER* && $key =~ ^sb_publishable_[A-Za-z0-9_-]+$ ]] || stop 'settings/school.properties is not finished. Open it and put in the address and the publishable key of the school.'
! grep -qvE '^[[:space:]]*(SUPABASE_URL|SUPABASE_PUBLISHABLE_KEY)[[:space:]]*=' <<< "$lines" || stop 'settings/school.properties may hold only the address and the publishable key. Remove the other lines.'
case ${url%/} in https://kvwjpzowmqhwlehrbxwx.supabase.co) school='PVN Hostel';; https://vlgrrsmjezjnoimmwash.supabase.co) school='TEST DATABASE, not the school';; *) stop 'The address in settings/school.properties is not PVN Hostel.';; esac
echo "School: $school"

# One browser stays open and is recorded: the Firefox of this kit, which has the extension already. All others are closed.
# A second setup keeps the browser of the first one.
if [[ ! $BROWSER ]]; then case $(cat "$D/browser.txt" 2>/dev/null || true) in *Edge) BROWSER=edge;; *Chrome) BROWSER=chrome;; *) BROWSER=firefox;; esac; fi
case $BROWSER in
    firefox) title='Firefox (workshop)' own=;;
    edge) title='Microsoft Edge' own=msedge.exe program=/opt/microsoft/msedge/msedge;;
    chrome) title='Google Chrome' own=chrome.exe program=/opt/google/chrome/chrome;;
    *) stop 'The browser can be firefox, chrome or edge.';;
esac
if [[ $own ]]; then
    [[ -x $program ]] || stop "$title is not on this PC. Install it first, or leave --browser out."
    version=$(runuser -u nobody -- $program --version 2>/dev/null | grep -oE '[0-9]+' | head -1 || true)
    ((${version:-0} >= 120)) || stop "$title is older than version 120. Update it first."
fi
echo "Browser for the students: $title"

current=$(sed -n 's/^PC_NAME=//p' "$D/pc.properties" 2>/dev/null || true)
if [[ ! $NUMBER && ! $QUIET ]]; then
    if [[ $current ]]; then read -rp "Number of this PC (it is $current now, press Enter to keep it): " NUMBER; else read -rp 'Number of this PC, for example 2: ' NUMBER; fi
fi
NUMBER=$(xargs <<< "${NUMBER:-$current}")
[[ $NUMBER =~ ^[A-Za-z0-9]([A-Za-z0-9\ _-]{0,28}[A-Za-z0-9])?$ ]] || stop 'Type the number of this PC, for example 2.'
[[ ! -e $E && ! -e $T || -e $D/workshop-kit.txt ]] || stop 'This PC already has kiosk settings that are not from this kit. Call Deepanjal.'

echo 'Copying the kiosk...'
# A running kiosk is closed here. Pages not sent yet wait on the disk and are sent later.
systemctl stop workshop-kiosk 2>/dev/null || true
for p in $(pgrep -x "java|firefox|firefox-bin"); do if [[ $(readlink "/proc/$p/exe") == "$T"/* ]]; then kill -9 "$p"; fi; done
rm -rf "$T"; mkdir -p "$T" "$D"; echo 'Set up by the workshop kit. 9-REMOVE-UBUNTU.sh removes this folder.' > "$D/workshop-kit.txt"
tar -xzf "$KIT/ubuntu/program.tar.gz" -C "$T" --no-same-owner; cp -r "$KIT/edge-extension" "$T/"; cp "$KIT/ubuntu/watch.sh" "$T/"
printf '%s\n' "$lines" > "$D/supabase.local.properties"
[[ -s $D/pairing-code.txt ]] || head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n' > "$D/pairing-code.txt"
cat > "$T/start.sh" <<'X'
#!/bin/bash
export ProgramData=/etc/workshop-kiosk; KIOSK_BROWSER_TOKEN=$(cat $ProgramData/LabControlStudentAgent/pairing-code.txt); export KIOSK_BROWSER_TOKEN
cd "$HOME" && exec /opt/workshop-kiosk/runtime/bin/java -Xmx256m -jar /opt/workshop-kiosk/kiosk.jar --student
X
cat > "$T/show-code.sh" <<'X'
#!/bin/bash
f=/etc/workshop-kiosk/LabControlStudentAgent/pairing-code.txt
if command -v zenity >/dev/null; then zenity --text-info --title='Pairing code: press Ctrl+A, then Ctrl+C' --width=560 --height=160 --filename=$f; else xdg-open $f; fi
X
entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\nTerminal=false\nCategories=Education;\n' "$2" "$3" "$4" > "/usr/share/applications/$1.desktop"; }
entry workshop-kiosk 'Workshop kiosk' "$T/start.sh" computer
entry workshop-kiosk-code 'Pairing code' "$T/show-code.sh" dialog-password
# Closed on this PC as long as the kiosk runs, also before a student signs in.
for name in msedge chrome firefox other-firefox brave opera vivaldi chromium epiphany falkon konqueror midori librewolf waterfox palemoon seamonkey zen floorp; do [[ $name.exe == "$own" || $name == firefox && $BROWSER == firefox ]] || echo "$name.exe"; done > "$D/always-blocked.txt"
# The rules of a class leave the browser of this PC open.
echo "${own:-firefox.exe}" > "$D/never-blocked.txt"
# The kit's Firefox stands next to the one of the PC. The icons of the PC's Firefox open it until the removal.
put_firefox() {
    tar -xJf "$KIT/ubuntu/firefox-esr.tar.xz" -C "$T" --no-same-owner && cp "$KIT/ubuntu/kiosk.xpi" "$T/" || stop 'Firefox could not be unpacked. Free some space and run this again.'; mkdir -p "$T/firefox/distribution"
    sed "s|@XPI@|$T/kiosk.xpi|; s|@TOKEN@|$(cat "$D/pairing-code.txt")|" "$KIT/ubuntu/policies.json" > "$T/firefox/distribution/policies.json"
    # Rules of the school for Firefox would win over ours. They come back with the removal.
    if [[ -e /etc/firefox/policies/policies.json ]]; then mv /etc/firefox/policies/policies.json "$D/firefox-policies-before.json"; fi
    # A folder of its own for bookmarks and settings. The PC's own Firefox keeps its folder untouched.
    printf '#!/bin/bash\np="$HOME/.workshop-firefox"; mkdir -p "$p"; exec %s/firefox/firefox --profile "$p" "$@"\n' "$T" > "$T/firefox.sh"
    mkdir -p /usr/local/share/applications
    for name in firefox firefox_firefox workshop-firefox; do
        f=/usr/local/share/applications/$name.desktop
        [[ -e $f ]] || printf '[Desktop Entry]\nType=Application\nName=Firefox (workshop)\nExec=%s/firefox.sh %%u\nIcon=%s/firefox/browser/chrome/icons/default/default128.png\nTerminal=false\nStartupWMClass=firefox-esr\nCategories=Network;WebBrowser;\nMimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;\nX-Workshop-Kiosk=true\n' "$T" "$T" > "$f"
    done
    # Newer Ubuntu lets only known programs build their own safety box.
    if [[ -e /proc/sys/kernel/apparmor_restrict_unprivileged_userns && -e /etc/apparmor.d/abi/4.0 ]]; then
        printf 'abi <abi/4.0>,\nprofile workshop-kiosk-firefox %s/firefox/firefox{,-bin} flags=(unconfined) {\n  userns,\n}\n' "$T" > /etc/apparmor.d/workshop-kiosk-firefox
        apparmor_parser -r /etc/apparmor.d/workshop-kiosk-firefox || rm -f /etc/apparmor.d/workshop-kiosk-firefox
    fi
}
undo_firefox() {
    if [[ -e $D/firefox-policies-before.json ]]; then mkdir -p /etc/firefox/policies; mv "$D/firefox-policies-before.json" /etc/firefox/policies/policies.json; fi
    for f in /usr/local/share/applications/{firefox,firefox_firefox,workshop-firefox}.desktop; do if grep -qs '^X-Workshop-Kiosk' "$f"; then rm "$f"; fi; done
}
# Windows without the extension: private and guest windows and new profiles.
edge_policy=/etc/opt/edge/policies/managed/workshop-kiosk.json chrome_policy=/etc/opt/chrome/policies/managed/workshop-kiosk.json
rm -f $edge_policy $chrome_policy; undo_firefox
case $BROWSER in
    firefox) put_firefox;;
    edge) mkdir -p "$(dirname $edge_policy)"; echo '{"InPrivateModeAvailability": 1, "BrowserGuestModeEnabled": false, "BrowserAddProfileEnabled": false}' > $edge_policy;;
    chrome) mkdir -p "$(dirname $chrome_policy)"; echo '{"IncognitoModeAvailability": 1, "BrowserGuestModeEnabled": false, "BrowserAddPersonEnabled": false}' > $chrome_policy;;
esac
echo "$title" > "$D/browser.txt"
[[ -r /sys/class/dmi/id/product_uuid ]] || note 'The id of the mainboard cannot be read. If this PC is a copy of another one, check on the dashboard that both are there.'
echo "Registering this PC as $NUMBER..."
if ! answer=$(ProgramData=$E "$T/runtime/bin/java" -jar "$T/kiosk.jar" --register "$NUMBER" 2>/dev/null); then stop "The kiosk is installed, but the PC has no number yet. $answer
Then run this again."; fi
# Students may read and start the kiosk, only administrators may change it.
chown -R root:root "$T" "$E"; chmod -R u=rwX,go=rX "$T" "$E"; chmod 755 "$T"/*.sh
# The system starts the watchdog with the PC and again if it stops. The watchdog starts the kiosk.
cat > $UNIT <<X
[Unit]
Description=Starts the workshop kiosk in every signed-in desktop
After=systemd-logind.service
StartLimitIntervalSec=0
[Service]
ExecStart=/bin/bash $T/watch.sh
Restart=always
RestartSec=5
KillMode=process
[Install]
WantedBy=multi-user.target
X
systemctl daemon-reload; systemctl enable --quiet workshop-kiosk; systemctl restart workshop-kiosk
printf '\n\e[32mDONE. %s School: %s.\e[0m\n' "$answer" "$school"
echo 'Check it on the dashboard, under "Registered computers".'
echo "Date and time on this PC: $(date '+%A %-d %B %Y, %H:%M'). Is it right?"
echo "The kiosk starts by itself at every sign-in and closes every browser but $title, for every account, until it is removed."
echo 'If somebody ends the kiosk, it comes back within a minute.'
echo "$title opens no private and no guest windows until then."
if [[ $own ]]; then echo "Next: the step for the browser in the guide ($title). The folder is $T/edge-extension."
else echo 'The extension is in it already, there is nothing to pair. Next: restart this PC and sign in as a student.'; fi
