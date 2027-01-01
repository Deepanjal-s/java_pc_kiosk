#!/bin/bash
# Removes what setup.sh put on this Ubuntu PC. Run with sudo.
export LC_ALL=C.UTF-8 PATH=/usr/sbin:/usr/bin:/sbin:/bin; T=/opt/workshop-kiosk; E=/etc/workshop-kiosk; D=$E/LabControlStudentAgent
[[ $EUID == 0 ]] || { echo 'STOP: Please type: sudo bash 9-REMOVE-UBUNTU.sh'; exit 1; }
trap 'printf "\e[31mSTOP: Line $LINENO did not work. Take a photo of this window and call Deepanjal.\e[0m\n"; exit 1' ERR
[[ ! -e $E && ! -e $T || -e $D/workshop-kit.txt ]] || { echo 'STOP: These kiosk files are not from this kit. They stay.'; exit 1; }
# Records wait in the folder of the service, which goes with the kiosk. Those of an older kiosk wait in the home folders and stay there. After the removal nobody sends them.
waiting=$(find "$D/private/pending" -name '*.json' 2>/dev/null | wc -l); old=0
while IFS=: read -r _ _ id _ _ home _; do ((id >= 1000)) || continue; n=$(find "$home/.kiosk/pending" -name '*.json' 2>/dev/null | wc -l); old=$((old + n)); done < <(getent passwd)
if ((waiting + old)); then
    printf '\e[33m%s records of this PC are not sent yet. Connect the internet and wait 2 minutes.\e[0m\n' "$((waiting + old))"
    if ((old)); then echo "$old of them are from an older kiosk. They wait in the home folders and stay there."; fi
    if [[ $1 != --no-questions ]]; then read -rp 'To remove the kiosk without sending them, type REMOVE: ' answer; [[ $answer == REMOVE ]] || { echo 'Nothing was removed.'; exit 1; }; fi
fi
browser=$(cat "$D/browser.txt" 2>/dev/null || echo 'the browser')
# The watchdog first, or it would start the kiosk again.
for unit in workshop-kiosk workshop-kiosk-agent; do systemctl disable --now --quiet $unit 2>/dev/null || true; rm -f /etc/systemd/system/$unit.service; done
for p in $(pgrep -x "java|firefox|firefox-bin"); do if [[ $(readlink "/proc/$p/exe") == "$T"/* ]]; then kill -9 "$p"; fi; done
systemctl daemon-reload; systemctl reset-failed 'workshop-kiosk*' 2>/dev/null || true
rm -f /etc/opt/{edge,chrome}/policies/managed/workshop-kiosk.json /usr/share/applications/workshop-kiosk{,-code}.desktop
if [[ -e $D/firefox-policies-before.json ]]; then mkdir -p /etc/firefox/policies; mv "$D/firefox-policies-before.json" /etc/firefox/policies/policies.json; fi
for f in /usr/local/share/applications/{firefox,firefox_firefox,workshop-firefox}.desktop; do if grep -qs '^X-Workshop-Kiosk' "$f"; then rm "$f"; fi; done
if [[ -e /etc/apparmor.d/workshop-kiosk-firefox ]]; then apparmor_parser -R /etc/apparmor.d/workshop-kiosk-firefox || true; rm /etc/apparmor.d/workshop-kiosk-firefox; fi
rm -rf "$T" "$E" /run/workshop-kiosk
# What the kiosk and its Firefox left in the home folders. Records that were not sent stay.
while IFS=: read -r _ _ id _ _ home _; do
    ((id >= 1000 && id != 65534)) && [[ -d $home && $home != / ]] || continue
    rm -rf --one-file-system "$home/.workshop-firefox"
    if [[ $(find "$home/.kiosk/pending" -name '*.json*' 2>/dev/null) ]]; then echo "Records that were not sent stay in $home/.kiosk."; else rm -rf --one-file-system "$home/.kiosk"; fi
done < <(getent passwd)
if [[ $browser == Firefox* ]]; then printf '\e[32mRemoved. The Firefox of this PC works as before.\e[0m\n'
else printf '\e[32mRemoved. Now open %s, Extensions, and remove "Lab Control Managed Websites" there.\e[0m\n' "$browser"; fi
