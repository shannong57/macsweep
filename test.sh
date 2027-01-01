#!/usr/bin/env bash
# Runs macsweep against a throwaway fake $HOME. Usage: ./test.sh
# shellcheck disable=SC2016  # stub bodies expand when the stub runs
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home dir"     # space on purpose
outside="$root/outside"
export MACSWEEP_RECENT_DAYS=0   # fixtures are new; the recent-change mark has its own test at the end

fail() { echo "FAIL: $*"; exit 1; }
mk() { mkdir -p "$(dirname "$1")"; head -c "${2:-2048}" /dev/zero > "$1"; }

mk "$HOME/Library/Caches/com.foo/blob" 200000
mk "$HOME/Library/Logs/app.log"
mk "$HOME/.Trash/old file.zip"
mk "$HOME/.npm/_cacache/x"
mk "$HOME/Documents/keep.txt"
mk "$outside/precious.txt"
ln -s "$outside" "$HOME/Library/Caches/link-out"   # must remove the link, not the target
ln -s "$outside" "$HOME/Library/Developer/Xcode/DerivedData" 2>/dev/null \
  || { mkdir -p "$HOME/Library/Developer/Xcode"; ln -s "$outside" "$HOME/Library/Developer/Xcode/DerivedData"; }

ms="$here/macsweep"
# No test may ask a real Xcode to delete simulators.
mkdir -p "$root/bin"
for c in xcode-select xcrun mdfind sfltool xprotect crontab; do printf '#!/bin/sh\nexit 2\n' > "$root/bin/$c"; chmod +x "$root/bin/$c"; done
export PATH="$root/bin:$PATH"

out=$("$ms" scan); echo "$out" | grep -q "caches" || fail "scan output: $out"
"$ms" clean --dry-run >/dev/null
[ -f "$HOME/Library/Logs/app.log" ] || fail "dry run deleted files"
"$ms" clean bogus 2>/dev/null && fail "accepted unknown category"
"$ms" clean </dev/null &>/dev/null && fail "cleaned without a tty or --yes"

"$ms" clean caches logs --yes >/dev/null
[ -z "$(ls -A "$HOME/Library/Caches")" ] || fail "caches not cleared"
[ -d "$HOME/Library/Caches" ] || fail "caches dir itself removed"
[ -z "$(ls -A "$HOME/Library/Logs")" ] || fail "logs not cleared"
[ -f "$HOME/.Trash/old file.zip" ] || fail "trash touched when not selected"

"$ms" clean --yes >/dev/null
[ -z "$(ls -A "$HOME/.Trash")" ] || fail "trash not cleared"
[ -f "$HOME/Documents/keep.txt" ] || fail "deleted Documents"
[ -f "$outside/precious.txt" ] || fail "followed a symlink out of HOME"

# App caches: only the cache folders inside an app's data go, and never Apple's.
AS="$HOME/Library/Application Support"
mk "$AS/Fake Chat/Partitions/x/Code Cache/blob" 50000; mk "$AS/Fake Chat/Service Worker/CacheStorage/blob"
mk "$AS/Fake Chat/Local Storage/keep"; mk "$AS/Fake Chat/Cookies"; mk "$AS/com.apple.thing/Cache/keep"
ln -s "$outside" "$AS/Fake Chat/GPUCache"
"$ms" scan | grep -q "appcaches" || fail "scan misses appcaches"
"$ms" clean caches --yes >/dev/null; [ -f "$AS/Fake Chat/Partitions/x/Code Cache/blob" ] || fail "caches took an app cache"
out=$("$ms" clean appcaches --dry-run)
echo "$out" | grep -q "Fake Chat (2 cache folders)" || fail "app caches not grouped by app: $out"
echo "$out" | grep -q "Code Cache" && fail "grouped preview still lists folders: $out"
"$ms" clean appcaches -n --verbose | grep -q "Partitions/x/Code Cache" || fail "--verbose doesn't list folders"
"$ms" clean appcaches --yes >/dev/null
[ ! -e "$AS/Fake Chat/Partitions/x/Code Cache/blob" ] && [ ! -e "$AS/Fake Chat/Service Worker/CacheStorage/blob" ] || fail "app caches not cleared"
[ -d "$AS/Fake Chat/Partitions/x/Code Cache" ] || fail "app cache folder itself removed"
[ -f "$AS/Fake Chat/Local Storage/keep" ] && [ -f "$AS/Fake Chat/Cookies" ] || fail "appcaches took app data"
[ -f "$AS/com.apple.thing/Cache/keep" ] || fail "appcaches took an Apple cache"
[ -f "$outside/precious.txt" ] || fail "appcaches followed a symlink out of HOME"
rm -rf "$AS/Fake Chat" "$AS/com.apple.thing"

mk "$HOME/big.bin" 3000000
"$ms" big --min 1 | grep -q "big.bin" || fail "big didn't find big.bin"
"$ms" big --min x 2>/dev/null && fail "accepted bad --min"
HOME=/ "$ms" scan 2>/dev/null && fail "ran with HOME=/"

# Menu: stdin stands in for the keyboard.
# shellcheck disable=SC2059  # the argument is the scripted keystrokes
menu() { printf "$1" | "$ms" menu; }
mk "$HOME/Library/Caches/a"; mk "$HOME/Library/Logs/b"
kept() { [ -f "$HOME/Library/Caches/a" ] && [ -f "$HOME/Library/Logs/b" ] || fail "$1"; }

menu "q\n" | grep -q "Clean up junk" || fail "menu not shown"
menu "q\n" | grep -q "  2. Clean up junk" || fail "menu numbers not 1. 2. 3."
menu "6.\nb\nq\n" | grep -q "Flush the DNS cache" || fail "choice with a dot not accepted"
menu "q\n" | grep -q $'\033' && fail "escape codes in captured output"
menu "2\n   \nb\nq\n" >/dev/null; kept "blank selection cleaned something"
menu "2\n9\n0\nx\n1 9\nb\nq\n" >/dev/null; kept "bad selection cleaned something"
menu "2\n1\nn\nb\nq\n" >/dev/null; kept "declining cleaned something"
menu "2\n1\n" >/dev/null; kept "end of input cleaned something"
menu "x\nq\n" | grep -q "Not a valid choice" || fail "bad main choice not rejected"
# On a real screen every answer clears it, and the result of the choice stays visible with the next menu.
if script -qc true /dev/null >/dev/null 2>&1; then   # util-linux script; the macOS one takes other arguments
  tty_menu() { script -qc "printf '$1' | '$ms' menu" /dev/null | tr -d "\r" | awk '{ n = split($0, a, "\033\\[2J"); if (n > 1) { buf = a[n] } else buf = buf "\n" $0 } END { print buf }'; }
  out=$(tty_menu "x\nq\n"); echo "$out" | grep -q "Not a valid choice" || fail "bad main choice wiped by the clear: $out"
  echo "$out" | grep -q "2. Clean up junk" || fail "next menu missing after the clear: $out"
  out=$(tty_menu "6\n9\nq\n"); echo "$out" | grep -q "Not a valid choice" || fail "submenu answer did not clear: $out"
  [ "$(echo "$out" | grep -c "Flush the DNS")" = 1 ] || fail "menu not shown exactly once after the clear: $out"
  echo "$out" | grep -q "Clean up junk" && fail "submenu answer left the main menu on screen: $out"
fi

menu "2\n1\ny\nb\nq\n" >/dev/null
[ ! -e "$HOME/Library/Caches/a" ] || fail "menu did not clean caches"
[ -f "$HOME/Library/Logs/b" ] || fail "menu cleaned logs when only caches picked"
menu "2\na\ny\nq\n" >/dev/null
[ ! -e "$HOME/Library/Logs/b" ] || fail "menu all did not clean logs"
[ -f "$HOME/Documents/keep.txt" ] || fail "menu deleted Documents"

menu "3\n1\n\n1\n\nq\n" | grep -q "big.bin" || fail "menu large files missed big.bin"
menu "3\n1\n~\n1\n\nq\n" | grep -q "big.bin" || fail "menu large files did not expand ~"
menu "3\n1\n/no/such/dir\nq\n" | grep -q "Not a folder" || fail "bad folder not rejected"
menu "3\n1\n\nabc\nq\n" | grep -q "whole number" || fail "bad size not rejected"
"$ms" </dev/null | grep -q TOTAL || fail "no terminal should still scan"

# Everything below runs against stubs: no real app, Trash or system setting is touched.
export MACSWEEP_ROOT="$root/sys"
calls="$root/calls"; : > "$calls"; export calls
mkdir -p "$root/bin" "$root/trashed" "$MACSWEEP_ROOT/usr/bin"; export trashed="$root/trashed"
stub() { printf '#!/usr/bin/env bash\necho "%s $*" >> "$calls"\n%s\n' "$1" "${2:-}" > "$root/bin/$1"; chmod +x "$root/bin/$1"; }
stub plutil '[ "$1" = -remove ] && exit 0; f="${@: -1}"; v=$(sed -n "s/^$2=//p" "$f" 2>/dev/null); [ -n "$v" ] && { printf "%s\n" "$v"; exit 0; }; echo "$f: Could not extract value, error: No value at that key path or invalid key path: $2"; exit 1   # as macOS 15 does'
# Includes the real process list, so a check that matches itself gets caught on a Mac.
stub ps 'echo "${PS_OUT:-}"; /bin/ps -axo command= 2>/dev/null || true'
cat > "$MACSWEEP_ROOT/usr/bin/trash" <<'S'
#!/usr/bin/env bash
shift
for f in "$@"; do case "$f" in *Stuck*|*Jammed*|*Xcode.app) exit 1 ;; esac; mv "$f" "$trashed/$(basename "$f")-$RANDOM"; done
S
chmod +x "$MACSWEEP_ROOT/usr/bin/trash"
# The Open at Login list is a file of "path<tab>name" lines. Like System Events, it gives no path once an app is gone.
export LOGIN_LIST="$root/logins"; : > "$LOGIN_LIST"
stub osascript 'case "$2" in
  list) [ -z "${NO_EVENTS:-}" ] || exit 1
    awk -F"\t" "{ print (system(\"test -e \\\"\" \$1 \"\\\"\") == 0 ? \$1 : \"\") \"\t\" \$2 }" "$LOGIN_LIST"; echo ;;
  remove) awk -F"\t" -v n="$4" "\$2 != n" "$LOGIN_LIST" > "$LOGIN_LIST.new"; mv "$LOGIN_LIST.new" "$LOGIN_LIST" ;;
  *Stuck*|*Jammed*) exit 1 ;;
  *) mv "$2" "$trashed/$(basename "$2")-$RANDOM" ;;
esac'
export PATH="$root/bin:$PATH"

app() {  # app DIR NAME ID SIZE
  mkdir -p "$1/$2.app/Contents"
  printf 'CFBundleIdentifier=%s\nCFBundleShortVersionString=1.2.3\n' "$3" > "$1/$2.app/Contents/Info.plist"
  head -c "$4" /dev/zero > "$1/$2.app/Contents/pad"
}
A="$MACSWEEP_ROOT/Applications"; L="$HOME/Library"
app "$A" "Fake App" com.fake.app 900000
app "$A" Thing com.apple.Thing 800000
app "$HOME/Applications" Evil ../.. 20000
app "$A" Stuck com.fake.stuck 5000
mk "$L/Application Support/Fake App/data"
mk "$L/Application Support/com.fake.app/data"
mk "$L/Caches/com.fake.app/data"
mk "$L/Preferences/com.fake.app.plist"
mk "$L/Containers/com.fake.app/data"
mk "$L/Saved Application State/com.fake.app.savedState/data"
mk "$L/Caches/com.fake.app2/keep"
mk "$L/Caches/com.fake.stuck/keep"
mk "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app.plist"
# What a full uninstall also has to find: helpers, team-ID and group names, the maker's folder, crash reports.
full="Caches/com.fake.app.helper/x
Preferences/ByHost/com.fake.app.ABC123.plist
Group Containers/ABCDE12345.com.fake.app/x
Group Containers/group.com.fake.app/x
Application Scripts/com.fake.app/x
Cookies/com.fake.app.binarycookies
LaunchAgents/com.fake.app.agent.plist
Caches/Fake App/x
Application Support/Fake/App/x
Logs/DiagnosticReports/Fake App-2026-01-02-030405.ips"
mk "$MACSWEEP_ROOT/Library/PrivilegedHelperTools/com.fake.app.helper"
mk "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app2.plist"
stub sudo '"$@"'; stub launchctl; stub tccutil; stub killall
stub pkgutil '[ "$1" = --pkgs ] && printf "com.fake.app.pkg\ncom.fake.app2.pkg\ncom.fake.app.beta.pkg\ncom.solo.driver\n"; exit 0'
stub defaults '[ "$1" = export ] && printf "persistent-apps=2\npersistent-apps.1.tile-data.bundle-identifier=com.fake.app\n" > "$3"; exit 0'

out=$(menu "4\n1\nb\nb\nq\n")
echo "$out" | grep -q "Fake App" || fail "uninstall list missing app: $out"
# By name whatever the case, not by size: Stuck is the smallest and Evil sits in another folder.
[ "$(echo "$out" | awk '/^ *[0-9]+\. (Evil|Fake App|Stuck) / { printf "%s,", $2 }')" = "Evil,Fake,Stuck," ] || fail "uninstall list not in name order: $out"
app "$A" Fake com.fake.short 10
menu "4\n1\nb\nb\nq\n" | awk '/^ *[0-9]+\. Fake / { printf "%s,", $3 }' | grep -q "^1.2.3,App," || fail "a short name does not come before a longer one that starts with it"
rm -rf "$A/Fake.app"
anum() { menu "4\n1\nb\nb\nq\n" | awk -v n="$1" 'index($0, ". " n " ") { print $1 + 0; exit }'; }   # an app's number in that list
echo "$out" | grep -q "Thing" && fail "uninstall list shows Apple app"
"$ms" uninstall Thing --yes 2>/dev/null && fail "uninstalled an Apple app"
[ -d "$A/Thing.app" ] || fail "Apple app removed"
"$ms" uninstall "Fake App" </dev/null &>/dev/null && fail "uninstalled without a tty or --yes"
"$ms" uninstall Nope --yes 2>/dev/null && fail "accepted unknown app"
out=$("$ms" uninstall "Fake App" --dry-run </dev/null)
echo "$out" | grep -q "nothing removed" || fail "uninstall dry run: $out"
[ "$(echo "$out" | grep -c "Caches/com.fake.app$")" = 1 ] || fail "uninstall dry run lists an item twice: $out"
[ -d "$A/Fake App.app" ] && [ -f "$L/Caches/com.fake.app/data" ] || fail "uninstall dry run removed something"
grep -q "^sudo\|^tccutil\|^launchctl\|^killall\|^osascript - [^l]" "$calls" && fail "uninstall dry run ran a command: $(cat "$calls")"
menu "4\n1\n99\n0\nabc\nb\nb\nq\n" >/dev/null
menu "4\n1\n$(anum "Fake App")\nn\nb\nb\nq\n" >/dev/null
[ -d "$A/Fake App.app" ] || fail "uninstalled after declining"
PS_OUT="1 $A/Fake App.app/Contents/MacOS/Fake" "$ms" uninstall "fake app" --yes | grep -q "is running" || fail "running app not refused"
[ -d "$A/Fake App.app" ] || fail "removed a running app"
sleep 60 & pid=$!
out=$(PS_OUT="$pid $A/Fake App.app/Contents/MacOS/Fake" menu "4\n1\n$(anum "Fake App")\nn\nb\nb\nq\n")
echo "$out" | grep -q "Force quit it" || fail "no force quit offer: $out"
kill -0 "$pid" 2>/dev/null || fail "force quit without a yes"
[ -d "$A/Fake App.app" ] || fail "removed a running app after declining"
cp -R "$A/Fake App.app" "$root/fake-copy.app"
out=$(PS_OUT="$pid $A/Fake App.app/Contents/MacOS/Fake" menu "4\n1\n$(anum "Fake App")\ny\nb\nb\nq\n")
{ wait "$pid"; } 2>/dev/null && fail "force quit did not kill the app"
[ ! -e "$A/Fake App.app" ] || fail "not uninstalled after force quit: $out"
mv "$root/fake-copy.app" "$A/Fake App.app"

"$ms" uninstall Evil --yes >/dev/null
[ ! -e "$HOME/Applications/Evil.app" ] || fail "evil app not removed"
[ -f "$HOME/Documents/keep.txt" ] && [ -d "$L/Caches" ] || fail "app ID climbed out of Library"

out=$("$ms" uninstall Stuck --yes || true); echo "$out" | grep -q "Couldn't move" || fail "trash failure hidden: $out"
[ -d "$L/Caches/com.fake.stuck" ] || fail "removed leftovers when the app could not be moved"

app "$A" "Fake Beta" com.fake.app.beta 1000
(IFS=$'\n'; for p in $full; do mk "$L/$p"; done)
mk "$L/Caches/com.fake.app.beta/keep"                # Fake Beta is a separate, installed app
mk "$L/Application Support/Other/Fake App/keep"     # another app's folder about this one
mk "$L/Logs/DiagnosticReports/Fake App Helper-2026-01-02-030405.ips"
# The force-quit uninstall above already took these once.
mk "$L/Application Support/Fake App/data"; mk "$L/Caches/com.fake.app/data"; mk "$L/Preferences/com.fake.app.plist"
mk "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app.plist"
mk "$MACSWEEP_ROOT/Library/PrivilegedHelperTools/com.fake.app.helper"
: > "$calls"
out=$(menu "4\n1\n$(anum "Fake App")\ny\nb\nb\nq\n")
[ ! -e "$A/Fake App.app" ] || fail "menu did not uninstall"
(IFS=$'\n'; for p in $full; do [ ! -e "$L/$p" ] || fail "leftover kept: $p ($out)"; done)
for p in "Caches/com.fake.app.beta/keep" "Application Support/Other/Fake App/keep" "Logs/DiagnosticReports/Fake App Helper-2026-01-02-030405.ips"; do
  [ -f "$L/$p" ] || fail "took a file that isn't the app's: $p"
done
rm -rf "$A/Fake Beta.app"
for p in "Application Support/Fake App" "Application Support/com.fake.app" Caches/com.fake.app \
         Preferences/com.fake.app.plist Containers/com.fake.app "Saved Application State/com.fake.app.savedState"; do
  [ ! -e "$L/$p" ] || fail "leftover kept: $p"
done
[ -f "$L/Caches/com.fake.app2/keep" ] || fail "took another app's files"
[ ! -e "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app.plist" ] || fail "system-wide file kept: $out"
[ ! -e "$MACSWEEP_ROOT/Library/PrivilegedHelperTools/com.fake.app.helper" ] || fail "system-wide helper kept: $out"
[ -f "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app2.plist" ] || fail "took another app's system file"
echo "$out" | grep -q "deleted for good" || fail "no warning that system files skip the Trash: $out"
for c in "sudo launchctl bootout system/com.fake.app" "launchctl bootout gui/.*/com.fake.app.agent" "tccutil reset All com.fake.app" \
         "sudo pkgutil --forget com.fake.app.pkg" "plutil -remove persistent-apps.1 " "defaults import com.apple.dock" "killall Dock"; do
  grep -q -- "$c" "$calls" || fail "full uninstall skipped: $c ($(cat "$calls"))"
done
grep -q -- "--forget com.fake.app2.pkg\|--forget com.fake.app.beta.pkg" "$calls" && fail "forgot another app's package"
echo "$out" | grep -q "Moved" || fail "no result message"
log="$L/Application Support/macsweep/removed.log"
for c in "uninstall Fake App 1.2.3 (com.fake.app)" "trash    .*Caches/com.fake.app$" "deleted  .*LaunchDaemons/com.fake.app.plist" "forgot   com.fake.app.pkg"; do
  grep -q "$c" "$log" || fail "uninstall not logged: $c ($(cat "$log"))"
done
grep -q "com.fake.app2" "$log" && fail "logged a file that stayed"

# Solo Tool is its maker's only app, so everything under com.solo goes with it. Fake App above was not:
# Stuck shares com.fake, which is why com.fake.app2 survived. Similar names are offered, never taken unasked.
app "$A" "Solo Tool" com.solo.tool 9000
mk "$L/Caches/com.solo.updater/x"; mk "$L/Preferences/com.solo.other.plist"; mk "$L/Group Containers/ABCDE12345.com.solo.shared/x"
mk "$MACSWEEP_ROOT/Library/LaunchAgents/com.solo.loginscreen.plist"
mk "$L/Application Support/SoloSDK/x"; mk "$L/Caches/Solo Tool Cache/x"; mk "$L/Caches/Solomon/keep"
mk "$L/Caches/com.fake.stuck.solotool/keep"          # has the name in it, but is an installed app's
: > "$calls"
out=$(menu "4\n1\n$(anum "Solo Tool")\ny\n1\nb\nb\nq\n")
[ ! -e "$A/Solo Tool.app" ] || fail "Solo Tool not uninstalled: $out"
for p in "$L/Caches/com.solo.updater" "$L/Preferences/com.solo.other.plist" "$L/Group Containers/ABCDE12345.com.solo.shared" \
         "$MACSWEEP_ROOT/Library/LaunchAgents/com.solo.loginscreen.plist"; do
  [ ! -e "$p" ] || fail "maker's file kept though no other app of theirs is installed: $p ($out)"
done
echo "$out" | grep -q "last app installed from its maker" || fail "maker sweep not announced: $out"
grep -q -- "--forget com.solo.driver" "$calls" || fail "maker's package record kept"
echo "$out" | grep -q "may also belong to Solo Tool" || fail "similar names not offered: $out"
echo "$out" | grep -q "com.fake.stuck.solotool" && fail "offered an installed app's file: $out"
[ ! -e "$L/Application Support/SoloSDK" ] || fail "picked item not removed: $out"
[ -d "$L/Caches/Solo Tool Cache" ] || fail "removed a similar-named item that was not picked"
[ -f "$L/Caches/Solomon/keep" ] && [ -f "$L/Caches/com.fake.stuck.solotool/keep" ] || fail "took an unrelated file"
app "$A" "Solo Tool" com.solo.tool 9000
out=$("$ms" uninstall "Solo Tool" --yes)
echo "$out" | grep -q "left in place" && [ -d "$L/Caches/Solo Tool Cache" ] || fail "--yes removed a similar-named item: $out"
rm -rf "$L/Caches/Solo Tool Cache" "$L/Caches/Solomon" "$L/Caches/com.fake.stuck.solotool"

# Xcode is the one Apple app that can go. The trash stub refuses it, like a root-owned app, so Finder takes over.
app "$A" Xcode com.apple.dt.Xcode 5000
mk "$L/Preferences/com.apple.dt.Xcode.plist"
mk "$L/Developer/Xcode/Archives/keep"
: > "$calls"
out=$("$ms" uninstall xcode --yes)
[ ! -e "$A/Xcode.app" ] || fail "Xcode not removed: $out"
grep -q "osascript - .*Xcode" "$calls" || fail "Finder not tried after trash refused"
[ ! -e "$L/Preferences/com.apple.dt.Xcode.plist" ] || fail "Xcode leftover kept"
[ -f "$L/Developer/Xcode/Archives/keep" ] || fail "removed archived builds"
echo "$out" | grep -q "Library/Developer" || fail "Developer folder not mentioned: $out"

# Data under the name the app calls itself (Code for Visual Studio Code) goes with it, unless
# another installed app goes by that name.
app "$A" "Visual Thing Code" com.vis.code 5000; echo "CFBundleName=Vcode" >> "$A/Visual Thing Code.app/Contents/Info.plist"
app "$A" "Other Editor" com.other.editor 5000; echo "CFBundleName=vcode" >> "$A/Other Editor.app/Contents/Info.plist"
mk "$L/Application Support/Vcode/x"; mk "$L/Caches/Vcode/x"
"$ms" uninstall "Visual Thing Code" --dry-run | grep -q "/Vcode" && fail "would take a folder another installed app goes by"
rm -rf "$A/Other Editor.app"
"$ms" uninstall "Visual Thing Code" --dry-run | grep -q "Application Support/Vcode" || fail "dry run misses data under the app's own name"
"$ms" uninstall "Visual Thing Code" --yes >/dev/null
[ ! -e "$L/Application Support/Vcode" ] && [ ! -e "$L/Caches/Vcode" ] || fail "data under the app's own name left behind"

# Leftovers of apps that are already gone. Stuck (com.fake.stuck) is still installed.
R="$L/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"
meta() { mkdir -p "$1"; echo "MCMMetadataCreator=$2" > "$1/.com.apple.containermanagerd.metadata.plist"; }
# A removed app whose maker still has one installed counts only with a record that it was an app.
mk "$R/com.fake.sibling.sfl4"; mk "$L/Caches/com.fake.sibling/x"; mk "$L/Preferences/com.fake.sibling.helper.plist"
mk "$R/com.fake.stuck.sfl4"                                  # the installed app's own record
mk "$R/com.fake.inside.sfl4"; mk "$L/Caches/com.fake.inside/keep"   # a helper that lives inside Stuck.app
mkdir -p "$A/Stuck.app/Contents/Library/LoginItems/H.app/Contents"
echo "CFBundleIdentifier=com.fake.inside" > "$A/Stuck.app/Contents/Library/LoginItems/H.app/Contents/Info.plist"
# Group containers go by the app that created them.
meta "$L/Group Containers/group.com.gone.shared" com.gone.app
meta "$L/Group Containers/group.shared.things" com.fake.stuck
meta "$L/Group Containers/ABCDE12345.Office" com.fake.sibling          # shared with the maker's installed app
meta "$L/Group Containers/group.is.workflow.shortcuts" com.apple.siriactionsd
meta "$L/Group Containers/group.com.fake.family" com.gone.app          # named after an installed maker
mk "$L/Caches/com.gone.app/data"
mk "$L/Preferences/com.gone.app.plist"
mk "$L/HTTPStorages/com.gone.app.binarycookies"
mk "$L/Caches/com.fake.helper/keep"
mk "$L/Containers/ABCDE12345.com.fake.browser-helper/keep"
mk "$L/Preferences/com.apple.finder.plist"
mk "$L/Preferences/group.com.gone.shared.plist"
mk "$L/Caches/Some Folder/keep"
mk "$L/Caches/com.gone.DiskCache.Stuck/keep"          # a gone maker's ID, but named after the installed app Stuck
mk "$L/Caches/com.gone.cache.fake/keep"               # and after an installed maker (com.fake)
mk "$L/Caches/com.gone.unstuckable/x"                 # only contains the name: still a leftover
mk "$L/Caches/com.gone.WidgetMaker/x"
mk "$L/Application Support/Widget_Maker/x"            # named after the gone app above
mk "$L/Caches/com.gone.thing/x"
mk "$L/Application Support/Thing/keep"               # also the name of an installed app
mk "$HOME/bin/tool"
mkdir -p "$L/LaunchAgents"
echo "ProgramArguments.0=$HOME/bin/tool" > "$L/LaunchAgents/com.gone.tool.plist"
echo "ProgramArguments.0=$HOME/bin/missing" > "$L/LaunchAgents/com.gone.dead.plist"
mk "$A/Gone Vendor/readme"
mkdir -p "$A/Vendor Links"; ln -s "$A/Stuck.app" "$A/Vendor Links/Stuck"
mk "$A/Half.app/Contents/Resources/x"
mkdir -p "$A/Utilities"                                # macOS's own, often empty
mk "$A/Phone.app/Wrapper/Phone.app/Info.plist"
mkdir -p "$HOME/Applications/Chrome Apps.localized"
gone="$A/Gone Vendor
$A/Half.app
$L/Application Support/Widget_Maker
$L/Caches/com.gone.WidgetMaker
$L/Caches/com.gone.thing
$L/Caches/com.gone.unstuckable
$L/Caches/com.gone.app
$L/HTTPStorages/com.gone.app.binarycookies
$L/LaunchAgents/com.gone.dead.plist
$L/Preferences/com.gone.app.plist
$R/com.fake.sibling.sfl4
$L/Caches/com.fake.sibling
$L/Preferences/com.fake.sibling.helper.plist
$L/Group Containers/group.com.gone.shared"
IFS=$'\n'   # $gone holds paths with spaces
kept_left() {
  for p in "$L/Caches/com.fake.helper/keep" "$L/Containers/ABCDE12345.com.fake.browser-helper/keep" "$L/Preferences/com.apple.finder.plist" "$L/Preferences/group.com.gone.shared.plist" \
           "$L/Caches/Some Folder/keep" "$L/Caches/com.gone.DiskCache.Stuck/keep" "$L/Caches/com.gone.cache.fake/keep" "$L/Application Support/Thing/keep" "$L/LaunchAgents/com.gone.tool.plist" "$A/Vendor Links/Stuck" "$A/Phone.app/Wrapper/Phone.app/Info.plist" \
           "$HOME/Applications/Chrome Apps.localized" "$R/com.fake.stuck.sfl4" "$R/com.fake.inside.sfl4" "$L/Caches/com.fake.inside/keep" \
           "$L/Group Containers/group.shared.things" "$L/Group Containers/ABCDE12345.Office" "$L/Group Containers/group.is.workflow.shortcuts" \
           "$L/Group Containers/group.com.fake.family"; do
    [ -e "$p" ] || [ -L "$p" ] || fail "$1: $p"
  done
  [ -d "$A/Utilities" ] || fail "$1: Utilities"
}
out=$("$ms" leftovers </dev/null 2>&1 || true)
for p in $gone; do echo "$out" | grep -qF "$p" || fail "leftover not listed: $p ($out)"; done
[ "$(echo "$out" | grep -c '^ *[0-9]*\. ')" = 14 ] || fail "listed something it should keep: $out"
for p in $gone; do [ -e "$p" ] || fail "moved without a tty or --yes: $p"; done
mk "$L/Caches/com.gone.Jammed/x"
out=$("$ms" leftovers --yes || true)
echo "$out" | grep -q "Full Disk Access" || fail "no permission hint after a failed move: $out"
[ ! -e "$A/Half.app" ] && [ ! -e "$L/Caches/com.gone.app" ] || fail "leftovers not moved: $out"
rm -rf "$L/Caches/com.gone.Jammed"; kept_left "leftovers --yes took a kept file"
for p in $gone; do mk "$p/x"; done; meta "$L/Group Containers/group.com.gone.shared" com.gone.app
menu "4\n3\n99\nb\nb\nq\n" >/dev/null; menu "4\n3\n1\nn\nb\nb\nq\n" >/dev/null
for p in $gone; do [ -e "$p" ] || fail "menu moved after declining: $p"; done
menu "4\n3\n1\ny\nb\nb\nq\n" >/dev/null
[ ! -e "$A/Gone Vendor" ] && [ -e "$A/Half.app" ] || fail "menu moved the wrong item"
out=$(menu "4\n3\na\ny\n\nb\nq\n")
for p in $gone; do [ ! -e "$p" ] || fail "menu left $p"; done
echo "$out" | grep -q "No leftovers of removed apps found" || fail "list not refreshed: $out"
kept_left "menu took a kept file"
IFS=$' \t\n'
[ -d "$A/Thing.app" ] || fail "other Apple app removed"

# Leftovers also covers the folders uninstall does, /Library and installer records. In /Library only
# ID-named items count, and a maker with a working background job is still installed.
SL="$MACSWEEP_ROOT/Library"
mk "$L/Group Containers/ABCDE12345.com.gone.app/x"; mk "$L/Application Scripts/com.gone.app/x"
mk "$L/Group Containers/ABCDE12345.groups.com.apple.thing/keep"
mk "$SL/PrivilegedHelperTools/com.gone.app.helper"; mk "$SL/Application Support/Gone App/keep"
mk "$SL/Preferences/com.driver.thing.plist"; mk "$SL/Application Support/regid.1986-12.com.fake/keep"
mk "$L/Caches/com.stuck.Updater/keep"                # maker named like the installed app Stuck (com.fake.stuck)
printf 'Label=com.driver.daemon\nProgram=%s\n' "$HOME/bin/tool" > "$SL/LaunchDaemons/com.driver.daemon.plist"
stub pkgutil 'case "$1" in
  --pkgs) printf "com.gone.pkg\ncom.fake.live.pkg\ncom.apple.pkg.X\ncom.empty.pkg\ncom.fake.updated.pkg\n" ;;
  --pkg-info) echo "location: Applications" ;;
  --only-files) case "$3" in com.gone.pkg|com.fake.updated.pkg) echo "Gone.app/x" ;; com.fake.live.pkg) echo "Stuck.app/Contents/Info.plist" ;; esac ;;
esac; exit 0'
: > "$calls"
out=$("$ms" leftovers --yes)
for p in "$L/Group Containers/ABCDE12345.com.gone.app" "$L/Application Scripts/com.gone.app" "$SL/PrivilegedHelperTools/com.gone.app.helper"; do
  [ ! -e "$p" ] || fail "leftover kept: $p ($out)"
done
for p in "$L/Group Containers/ABCDE12345.groups.com.apple.thing/keep" "$SL/Application Support/Gone App/keep" \
         "$SL/Preferences/com.driver.thing.plist" "$SL/LaunchDaemons/com.driver.daemon.plist" "$SL/LaunchDaemons/com.fake.app2.plist" \
         "$SL/Application Support/regid.1986-12.com.fake/keep" "$L/Caches/com.stuck.Updater/keep"; do
  [ -f "$p" ] || fail "leftovers took a file it should keep: $p ($out)"
done
echo "$out" | grep -q "installer record com.gone.pkg" || fail "dead installer record not listed: $out"
grep -q -- "--forget com.gone.pkg" "$calls" || fail "dead installer record kept: $out"
grep -q -- "--forget com.fake.live.pkg\|--forget com.apple\|--forget com.empty\|--forget com.fake.updated" "$calls" && fail "forgot a live installer record"
echo "$out" | grep -q "removed for good" || fail "no warning that /Library items skip the Trash: $out"
grep -q "deleted  .*com.gone.app.helper" "$log" || fail "leftovers not logged: $(cat "$log")"
grep -q "forgot   com.gone.pkg" "$log" || fail "forgotten record not logged: $(cat "$log")"
rm -r "$SL/LaunchDaemons/com.driver.daemon.plist" "$SL/Preferences/com.driver.thing.plist" "$L/Caches/com.stuck.Updater"

# A maker's folder directly in ~/Library (Roblox keeps its installers and unpacked copies of its apps
# there). Spotlight reports those copies as apps; they must not keep the maker "installed".
roblox() {
  app "$L/Roblox/UnzippedBundle" RobloxPlayer com.roblox.RobloxPlayer 1000
  app "$L/Roblox/UnzippedBundle" RobloxStudio com.Roblox.RobloxStudio 1000
  mk "$L/Roblox/RobloxPlayer.zip"; mk "$L/Roblox/RobloxStudioInstaller/x"
}
roblox
dry() { "$ms" uninstall "$1" --dry-run | sed '/similar name/,$d'; }   # what it would take, without what it only offers
app "$A" Roblox com.roblox.RobloxPlayer 5000
app "$A" RobloxStudio com.Roblox.RobloxStudio 5000
app "$A" Fonts com.fonts.app 5000; app "$A" Mail2 com.mail.two 5000
mk "$L/Fonts/keep.ttf"; mk "$L/Mail/keep"; mk "$L/RobloxExtras/keep"; mk "$L/Rob/keep"; mk "$L/com.apple.Roblox/keep"
mk "$L/Fake/keep"                                    # com.fake still has Stuck installed
mk "$L/Caches/com.fonts.tool/x"; mk "$L/Caches/com.gone.tool2/x"; mk "$L/Gone/keep"
mk "$HOME/bin/gonejob"; mk "$L/Jobco/bin/job"; mk "$L/Caches/com.jobco.thing/x"
echo "ProgramArguments.0=$L/Jobco/bin/job" > "$L/LaunchAgents/com.jobco.agent.plist"
# An updater in an installed app's data is no install of its own, but its ID is in use.
app "$L/Application Support/Fake" Updater com.fake.updater 1000
mk "$R/com.fake.updater.sfl4"; mk "$L/Caches/com.fake.updater/keep"
stub mdfind 'case "$*" in *application-bundle*) find "$HOME/Library/Roblox" "$HOME/Library/Application Support/Fake" -name "*.app" 2>/dev/null ;; *) exit 2 ;; esac'
out=$(dry RobloxStudio)
echo "$out" | grep -q "Library/Roblox" && fail "would take the maker's folder while its other app is installed: $out"
out=$(dry Roblox)
echo "$out" | grep -q "Library/Roblox" && fail "would take a folder named like the app while the maker has another: $out"
"$ms" uninstall RobloxStudio --yes >/dev/null
[ -d "$L/Roblox/UnzippedBundle/RobloxStudio.app" ] || fail "took the maker's folder with its first app"
out=$(dry Roblox)
echo "$out" | grep -q "  $L/Roblox$" || fail "uninstall misses the maker's folder in ~/Library: $out"
echo "$out" | grep -q "RobloxExtras\$\|Library/Rob\$\|com.apple.Roblox\|Library/Fake\$" && fail "would take a folder that only partly matches: $out"
"$ms" uninstall Roblox --dry-run | grep -q "RobloxExtras" || fail "similar-named ~/Library folder not offered"
dry Fonts | grep -q "Library/Fonts" && fail "would take a system folder named like the app"
dry Mail2 | grep -q "Library/Mail" && fail "would take a system folder named like the maker"
"$ms" uninstall Roblox --yes >/dev/null
[ ! -e "$L/Roblox" ] || fail "maker's folder in ~/Library left behind"
grep -q "trash    $L/Roblox$" "$log" || fail "maker's folder not logged: $(cat "$log")"
# The same folder when the app was removed some other way.
roblox; rm -rf "$A/Fonts.app" "$A/Mail2.app"; mk "$L/Caches/com.mail.two/x"
out=$("$ms" leftovers </dev/null 2>&1 || true)
echo "$out" | grep -q "  $L/Roblox$" || fail "leftovers misses the maker's folder in ~/Library: $out"
echo "$out" | grep -q "  $L/Gone$" || fail "leftovers misses a folder named after a gone maker: $out"
echo "$out" | grep -q "Library/Fonts\$\|Library/Mail\$\|RobloxExtras\|Library/Rob\$\|com.apple.Roblox\|Library/Fake\$\|Library/Jobco\$\|com.fake.updater\|Application Support/Fake" &&
  fail "leftovers lists a ~/Library folder it should keep: $out"
"$ms" leftovers --yes >/dev/null
[ ! -e "$L/Roblox" ] && [ ! -e "$L/Gone" ] || fail "maker's folder not moved by leftovers"
grep -q "trash    $L/Gone$" "$log" || fail "leftover folder not logged: $(cat "$log")"
for p in Fonts/keep.ttf Mail/keep RobloxExtras/keep Rob/keep com.apple.Roblox/keep Fake/keep Jobco/bin/job Caches/com.fake.updater/keep \
         "Application Support/Fake/Updater.app/Contents/Info.plist"; do
  [ -f "$L/$p" ] || fail "leftovers took a ~/Library folder it should keep: $p"
done
rm -rf "$L/Fonts" "$L/Mail" "$L/RobloxExtras" "$L/Rob" "$L/com.apple.Roblox" "$L/Fake" "$L/Jobco" "$L/LaunchAgents/com.jobco.agent.plist" \
       "$L/Application Support/Fake" "$L/Caches/com.fake.updater" "$R/com.fake.updater.sfl4" "$HOME/bin/gonejob"
printf '#!/bin/sh\nexit 2\n' > "$root/bin/mdfind"

# What an installer put outside the Library folders. Each package is a file: its location, then
# its paths, folders ending in a slash.
P="${MACSWEEP_ROOT:?}"; mkdir -p "$root/pkgs"; export PKG_DIR="$root/pkgs"
stub pkgutil 'case "$1" in
  --pkgs) ls "$PKG_DIR" ;;
  --pkg-info) echo "location: $(head -n 1 "$PKG_DIR/$2")" ;;
  --only-files) tail -n +2 "$PKG_DIR/$3" | grep -v "/\$" ;;
  --only-dirs) tail -n +2 "$PKG_DIR/$3" | sed -n "s|/\$||p" ;;
  --forget) rm "${PKG_DIR:?}/$2" ;;
esac; exit 0'
pkg() {  # pkg ID LOCATION PATHS: records a package and puts its files there, except those in an app
  local f
  printf '%s\n%s\n' "$2" "$3" > "$PKG_DIR/$1"
  while read -r f; do case "$f" in *.app/*|"") ;; */) mkdir -p "$P/$2/$f" ;; *) mk "$P/$2/$f" 10 ;; esac; done <<< "$3"
}
acme() {  # an app, its installer record, and things next to its files that must survive it
  app "$A" Acme com.acme.app 9000
  pkg com.acme.app.pkg "" "Applications/Acme.app/Contents/Info.plist
Library/LaunchDaemons/com.acme.app.helper.plist
Library/Acme Shared/thing
usr/local/
usr/local/bin/
usr/local/bin/acme
usr/local/bin/both
usr/local/share/man/man1/acme.1
usr/local/lib/acme/
usr/local/lib/acme/lib one.dylib
usr/local/lib/acme/deep/
usr/local/lib/acme/deep/two
opt/acme/
opt/acme/bin/
opt/acme/bin/helper"
  # On the record too, but each is something else by now, or needs setting up by hand.
  printf '%s\n' usr/local/bin/acme-link usr/local/bin/acme-other usr/local/bin/brewed usr/local/moved/three etc/paths.d/acme etc/hosts >> "$PKG_DIR/com.acme.app.pkg"
  echo "Program=$P/opt/acme/bin/helper" > "$SL/LaunchDaemons/com.acme.app.helper.plist"
  ln -sfn "$A/Acme.app/Contents/Info.plist" "$P/usr/local/bin/acme-link"      # into the app itself: goes
  ln -sfn "$A/Stuck.app/Contents/Info.plist" "$P/usr/local/bin/acme-other"    # now another app's
  mk "$P/usr/local/Cellar/acme/1/bin/brewed" 10; ln -sfn ../Cellar/acme/1/bin/brewed "$P/usr/local/bin/brewed"   # now Homebrew's
  mk "$outside/moved/three" 10; ln -sfn "$outside/moved" "$P/usr/local/moved" # its folder is a link out of there
  mk "$P/private/etc/paths.d/acme" 10; mk "$P/private/etc/hosts" 10           # hosts: macOS's own, overwritten
  mk "$P/usr/local/bin/mine" 10; mk "$P/opt/acme/bin/mydata" 10               # on nobody's record
  pkg com.elsewhere.tool usr/local "bin/both
bin/elsewhere"
}
acme_kept() {
  local p
  for p in "$P/usr/local/bin/acme-other" "$P/usr/local/bin/brewed" "$P/usr/local/Cellar/acme/1/bin/brewed" "$P/usr/local/bin/both" "$P/usr/local/bin/elsewhere" \
           "$P/usr/local/bin/mine" "$P/opt/acme/bin/mydata" "$P/private/etc/hosts" "$outside/moved/three" "$SL/Acme Shared/thing" "$P/usr/local/share/man/man1"; do
    [ -e "$p" ] || [ -L "$p" ] || fail "$1 took something it should keep: $p ($out)"
  done
}
acme_files="$P/usr/local/bin/acme
$P/usr/local/bin/acme-link
$P/usr/local/share/man/man1/acme.1
$P/usr/local/lib/acme/lib one.dylib
$P/usr/local/lib/acme/deep/two
$P/opt/acme/bin/helper
$P/private/etc/paths.d/acme"
acme_gone() {
  local p
  while IFS= read -r p; do [ ! -e "$p" ] && [ ! -L "$p" ] || fail "$1 left the installer's file: $p ($out)"; done <<< "$acme_files"
}
acme
printf '%s\tAcme\n%s\tStuck\n' "$A/Acme.app" "$A/Stuck.app" > "$LOGIN_LIST"
mkdir -p "$A/Acme.app/Contents/Library/LoginItems/Acme Helper.app"
out=$("$ms" uninstall Acme --dry-run)
elsewhere=$(echo "$out" | sed -n '/installer put elsewhere/,/also put these/p')
for p in /usr/local/bin/acme /usr/local/bin/acme-link /usr/local/share/man/man1/acme.1 /private/etc/paths.d/acme /opt/acme/bin/helper "/usr/local/lib/acme (2 files)"; do
  echo "$elsewhere" | grep -q "$p\$" || fail "installer's file not listed: $p ($out)"
done
echo "$elsewhere" | grep -q "acme-other\|both\|brewed\|hosts\|three\|mine\|mydata" && fail "would take a file that isn't only the installer's: $out"
echo "$out" | sed -n '/also put these/,$p' | grep -q "/private/etc/hosts" || fail "no word on the installer's files that stay: $out"
echo "$out" | grep -q "Open at Login list: Acme$" || fail "login item not listed: $out"
echo "$out" | grep -q "background items of its own (Acme Helper)" || fail "app's own background items not mentioned: $out"
NO_EVENTS=1 "$ms" uninstall Acme --dry-run | grep -q "Login items: couldn't check" || fail "unreadable login items read as none"
while IFS= read -r p; do [ -e "$p" ] || fail "dry run removed $p"; done <<< "$acme_files"
[ "$(grep -c . "$LOGIN_LIST")" = 2 ] && [ -f "$PKG_DIR/com.acme.app.pkg" ] || fail "dry run changed the login items or records"
out=$("$ms" uninstall Acme --yes)
acme_gone uninstall; acme_kept uninstall
grep -q "deleted  .*/usr/local/lib/acme/lib one.dylib$" "$log" || fail "installer's file not logged: $(cat "$log")"
[ ! -e "$P/usr/local/lib/acme" ] && [ -d "$P/usr/local/lib" ] && [ -d "$P/usr/local/bin" ] || fail "wrong folders removed: $out"
echo "$out" | grep -q "didn't put there: .*/opt/acme$" || fail "no word on a folder that isn't empty: $out"
[ "$(cut -f2 "$LOGIN_LIST")" = Stuck ] || fail "wrong login items left: $(cat "$LOGIN_LIST")"
grep -q "login    Acme" "$log" || fail "login item not logged"
echo "$out" | grep -q "Kept the installer record com.acme.app.pkg" && [ -f "$PKG_DIR/com.acme.app.pkg" ] || fail "record dropped while files on it remain: $out"

# The same when the app was thrown away by hand. While a startup job still runs one of the files, all of them stay.
acme; rm -rf "${A:?}/Acme.app"; printf '%s\tAcme\n%s\tStuck\n' "$A/Acme.app" "$A/Stuck.app" > "$LOGIN_LIST"
out=$("$ms" leftovers </dev/null 2>&1 || true)
echo "$out" | grep -q "com.acme.app.pkg" && fail "listed files a startup job still runs: $out"
rm "$SL/LaunchDaemons/com.acme.app.helper.plist"
# Tools without an app (Go, the AWS CLI) are never leftovers, nor is a package with one of its apps still there.
pkg org.golang.go usr/local "go/
go/bin/
go/bin/go"
pkg com.suite.pkg "" "Applications/Suite One.app/x
Applications/Suite Two.app/x
usr/local/bin/suite"
app "$A" "Suite Two" net.suitetwo.app 100
out=$("$ms" leftovers </dev/null 2>&1 || true)
echo "$out" | grep -q "installer record com.acme.app.pkg, and these files" || fail "leftovers misses what a gone app's installer put elsewhere: $out"
echo "$out" | grep -q "/usr/local/lib/acme (2 files)" || fail "leftovers doesn't show those files: $out"
echo "$out" | grep -q "org.golang.go\|com.suite.pkg\|com.elsewhere.tool\|/both\|login item Stuck" && fail "leftovers lists something in use: $out"
echo "$out" | grep -q "login item Acme$" || fail "leftovers misses the login item of a gone app: $out"
out=$("$ms" leftovers acme.app.pkg --yes)
[ "$(grep -c . "$LOGIN_LIST")" = 2 ] || fail "name filter took a login item it did not match"
acme_gone leftovers; acme_kept leftovers
"$ms" leftovers --yes >/dev/null
[ "$(cut -f2 "$LOGIN_LIST")" = Stuck ] || fail "leftovers kept the login item of a gone app: $(cat "$LOGIN_LIST")"
[ -f "$P/usr/local/go/bin/go" ] && [ -f "$P/usr/local/bin/suite" ] && [ -f "$PKG_DIR/org.golang.go" ] || fail "leftovers took a tool still in use"

# Removing a maker's last app offers its other packages, since one may be a tool of its own. What a suite's
# package installed stays while another of its apps does.
app "$A" Reader com.bigco.reader 100; app "$A" "Suite One" net.suiteone.app 100
pkg com.bigco.cli usr/local "bigco/
bigco/cli"
pkg com.bigco.gone usr/local "bigco/never"; rm "$P/usr/local/bigco/never"
out=$("$ms" uninstall Reader --yes)
echo "$out" | grep -q "installer record com.bigco.cli, and these files" || fail "maker's other package not offered: $out"
[ -f "$P/usr/local/bigco/cli" ] && [ -f "$PKG_DIR/com.bigco.cli" ] || fail "--yes took a maker's other tool: $out"
[ ! -e "$PKG_DIR/com.bigco.gone" ] || fail "maker's empty record kept: $out"
app "$A" Reader com.bigco.reader 100
menu "4\n1\n$(anum Reader)\ny\n1\nb\nb\nq\n" >/dev/null
[ ! -e "$P/usr/local/bigco" ] && [ ! -e "$PKG_DIR/com.bigco.cli" ] || fail "picked package not removed"
"$ms" uninstall "Suite One" --yes >/dev/null
[ -f "$P/usr/local/bin/suite" ] && [ -f "$PKG_DIR/com.suite.pkg" ] || fail "took a suite's file while its other app is there"

# A record whose only file left is another package's too is of no more use.
app "$A" "Pair App" com.pair.app 100
pkg com.pair.app.pkg "" "usr/local/bin/both
usr/local/bin/pair"
"$ms" uninstall "Pair App" --yes >/dev/null
[ ! -e "$P/usr/local/bin/pair" ] && [ -f "$P/usr/local/bin/both" ] && [ ! -e "$PKG_DIR/com.pair.app.pkg" ] || fail "shared file taken, or a record kept only for it"

# Refused admin rights: the files stay, and so does the record that lists them.
acme; stub sudo 'exit 1'
out=$("$ms" uninstall Acme --yes)
[ -f "$P/usr/local/bin/acme" ] && [ -f "$PKG_DIR/com.acme.app.pkg" ] || fail "record lost though its files are still there: $out"
echo "$out" | grep -q "Couldn't delete all of its installer's files" || fail "refused admin rights not reported: $out"
stub sudo '"$@"'; stub pkgutil; : > "$LOGIN_LIST"; rm "$SL/LaunchDaemons/com.acme.app.helper.plist"
rm -rf "${root:?}/pkgs" "${root:?}/sys/usr/local" "${root:?}/sys/opt" "${root:?}/sys/private" "${root:?}/sys/Library/Acme Shared" "${root:?}/sys/Applications/Suite Two.app"

stub brew '[ "$1" = outdated ] && echo "git (2.1) < 2.2"'
stub softwareupdate 'printf "Software Update found:\n* Label: macOS 99.1\n\tTitle: macOS\n"'
out=$(menu "4\n2\n\nb\nq\n")
echo "$out" | grep -q "git (2.1)" || fail "brew update missing: $out"
echo "$out" | grep -q "macOS 99.1" || fail "macOS update missing: $out"
echo "$out" | grep -q "mas" || fail "no hint for missing mas: $out"
grep -q "brew upgrade" "$calls" && fail "updates installed something"

# Startup items
stub launchctl '[ "$1" = print-disabled ] && case "$2" in gui/*) echo "  \"com.fake.off\" => disabled" ;; esac; exit 0'
stub codesign 'case "$*" in *nosig*) exit 1 ;; *-dv*) echo "Authority=Developer ID Application: Fake Inc. (ABC123)" >&2 ;; esac; exit 0'
agent() {  # agent DIR LABEL PROGRAM
  mkdir -p "$1"; printf 'Label=%s\nProgram=%s\n' "$2" "$3" > "$1/$2.plist"
}
good="$root/bin/good"; : > "$good"; nosig="$root/bin/nosig"; : > "$nosig"
UA="$L/LaunchAgents"
agent "$UA" com.fake.agent "$good"
agent "$UA" com.fake.off "$good"
agent "$UA" com.fake.unsigned "$nosig"
agent "$UA" com.fake.zgone /no/such/program
agent "$UA" 'com.fake.x;rm' "$good"
rm "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.app2.plist"
agent "$MACSWEEP_ROOT/Library/LaunchDaemons" com.fake.daemon "$good"

out=$(menu "5\nb\nq\n")
echo "$out" | grep "com.fake.agent" | grep -q "Fake Inc." || fail "signer not shown: $out"
echo "$out" | grep "com.fake.off" | grep -q "off" || fail "disabled state not shown: $out"
echo "$out" | grep "com.fake.unsigned" | grep -q "! not signed" || fail "unsigned not flagged: $out"
echo "$out" | grep "com.fake.zgone" | grep -q "! program missing" || fail "missing not flagged: $out"
echo "$out" | grep -q "Login Items" || fail "login items pointer missing: $out"

num() { "$ms" startup | awk -v l="$1" 'index($0, l) { print $1 + 0; exit }'; }
: > "$calls"
menu "5\n$(num com.fake.agent)\nn\nb\nq\n" >/dev/null
grep -q "launchctl disable" "$calls" && fail "changed an item after declining"
menu "5\n99\nabc\nb\nq\n" >/dev/null
grep -q "launchctl disable" "$calls" && fail "bad choice changed an item"
menu "5\n$(num com.fake.agent)\ny\nb\nq\n" >/dev/null
grep -q "launchctl disable gui/$(id -u)/com.fake.agent" "$calls" || fail "item not disabled"
grep -q "launchctl bootout gui/$(id -u)/com.fake.agent" "$calls" || fail "item not stopped"
menu "5\n$(num com.fake.off)\ny\nb\nq\n" >/dev/null
grep -q "launchctl enable gui/$(id -u)/com.fake.off" "$calls" || fail "item not enabled"

: > "$calls"
out=$(menu "5\n$(num com.fake.daemon)\nb\nq\n")
echo "$out" | grep -q "sudo launchctl disable system/com.fake.daemon" || fail "daemon command not shown: $out"
grep -q "launchctl disable" "$calls" && fail "changed a system item"
out=$(menu "5\n$(num 'com.fake.x;rm')\nb\nq\n")
echo "$out" | grep -q "unusual" || fail "odd label not refused: $out"
grep -q "launchctl disable" "$calls" && fail "acted on an odd label"
"$ms" startup disable com.fake.nope 2>/dev/null && fail "accepted unknown item"
"$ms" startup bogus 2>/dev/null && fail "accepted unknown startup action"
"$ms" startup disable com.fake.agent >/dev/null
grep -q "launchctl disable gui/$(id -u)/com.fake.agent" "$calls" || fail "direct disable failed"

# Maintenance
stub sudo
stub diskutil
stub tmutil 'echo "Snapshot dates for disk /:"; for d in ${SNAPS:-}; do echo "$d"; done'
ls="$MACSWEEP_ROOT/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support"
mkdir -p "$ls"; printf '#!/usr/bin/env bash\necho "lsregister $*" >> "$calls"\n' > "$ls/lsregister"; chmod +x "$ls/lsregister"

: > "$calls"
menu "6\n1\nn\n2\nn\n4\nn\n5\nn\n9\nb\nq\n" >/dev/null
[ ! -s "$calls" ] || fail "maintenance ran after declining: $(cat "$calls")"
menu "6\n1\ny\nb\nq\n" >/dev/null
grep -q "sudo dscacheutil -flushcache" "$calls" || fail "DNS not flushed"
grep -q "sudo killall -HUP mDNSResponder" "$calls" || fail "mDNSResponder not restarted"
menu "6\n2\ny\nb\nq\n" >/dev/null
grep -q "sudo mdutil -E /" "$calls" || fail "Spotlight not rebuilt"
menu "6\n4\ny\nb\nq\n" >/dev/null
grep -q "lsregister -r -f -apps local,system,user" "$calls" || fail "Open With not rebuilt"
menu "6\n5\ny\nb\nq\n" >/dev/null
grep -q "diskutil verifyVolume /" "$calls" || fail "disk not checked"

menu "6\n3\nb\nq\n" | grep -q "No local snapshots" || fail "empty snapshot list not reported"
export SNAPS=$'2026-11-01-055050\n2026-11-01-070958'
: > "$calls"
menu "6\n3\nn\nb\nq\n" | grep -q "2 local snapshots" || fail "snapshot count not shown"
grep -q deletelocalsnapshots "$calls" && fail "removed snapshots after declining"
menu "6\n3\ny\nb\nq\n" >/dev/null
[ "$(grep -c "sudo tmutil deletelocalsnapshots" "$calls")" = 2 ] || fail "snapshots not removed"
unset SNAPS
stub sudo 'exit 1'
menu "6\n1\ny\nb\nq\n" | grep -q "didn't work" || fail "failed task reported as done"

# Security check
stub spctl 'echo "assessments disabled"'
stub csrutil 'echo "System Integrity Protection status: enabled."'
stub fdesetup 'echo "FileVault is On."'
stub profiles 'echo "There are no configuration profiles installed for user x"'
fw="$MACSWEEP_ROOT/usr/libexec/ApplicationFirewall/socketfilterfw"
mkdir -p "$(dirname "$fw")"; printf '#!/usr/bin/env bash\necho "Firewall is disabled. (State = 0)"\n' > "$fw"; chmod +x "$fw"
app "$A" nosig com.fake.nosig 1000
agent "$MACSWEEP_ROOT/Library/LaunchDaemons" com.fake.baddaemon /no/such/program
agent "$UA" com.fake.real "$nosig"

out=$("$ms" security)
echo "$out" | grep -q "!   Gatekeeper is off" || fail "Gatekeeper off not flagged: $out"
echo "$out" | grep -q "ok  FileVault is on" || fail "FileVault on not shown: $out"
echo "$out" | grep -q "!   Firewall is off" || fail "disabled firewall read as on: $out"
echo "$out" | grep -q "ok  None installed" || fail "profiles not read: $out"
echo "$out" | grep "nosig.app" | grep -q "! not signed" || fail "unsigned app not flagged: $out"
echo "$out" | grep -q "Stuck.app" && fail "signed app flagged: $out"
echo "$out" | grep -q "com.fake.unsigned" || fail "flagged startup item missing: $out"
echo "$out" | grep -q "com.fake.agent" && fail "good startup item flagged: $out"
echo "$out" | grep -q "not a malware scan" || fail "no malware scan disclaimer"
echo "$out" | grep -qi "no malware\|clean bill\|you are safe" && fail "report claims safety: $out"

stub profiles 'echo "There are 2 user configuration profiles installed for x"'
"$ms" security | grep -q "!   Profiles are installed" || fail "profiles not flagged"
stub profiles 'exit 1'
"$ms" security | grep -q "?   Couldn" || fail "failed profile check read as fine"
stub spctl 'exit 1'
"$ms" security | grep -q "?   Gatekeeper" || fail "failed Gatekeeper check read as fine"

# Apple's malware protection, login items, cron jobs and programs in odd places.
echo "$out" | grep -q "?   Malware definitions" || fail "unreadable XProtect read as fine: $out"
echo "$out" | grep -A1 "Login items" | grep -q "?   Couldn't check" || fail "unreadable login items read as fine: $out"
stub xprotect 'case "$1" in version) echo "Version: 5377 Installed: ${XP_DATE:-2020-01-01} 01:22:21 +0000" ;; status) echo "XProtect launch scans: enabled"; echo "XProtect background scans: ${XP_BG:-enabled}" ;; esac'
stub crontab 'echo "# a comment"; echo; echo "* * * * * /tmp/x"'
stub sfltool 'cat "$BTM"'
export BTM="$root/btm"
cat > "$BTM" <<EOF
 Records for UID 0 : AAAA
 #1:
                 Name: Other User Item
                 Type: app (0x2)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 2.com.other.item
                  URL: /Applications/Other.app
 Records for UID $(id -u) : BBBB
 #1:
                 Name: Good Helper
       Developer Name: Good Inc.
      Team Identifier: ABCDE12345
                 Type: login item (0x4)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 4.com.good.helper
                  URL: Contents/Library/LoginItems/Good Helper.app
 #2:
                 Name: Sneaky
       Developer Name: (null)
                 Type: app (0x2)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 2.com.sneaky.app
                  URL: /Users/Shared/Sneaky.app
 #3:
                 Name: WeatherMenu
       Developer Name: (null)
                 Type: login item (0x4)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 4.com.apple.weather.menu
 #4:
                 Name: Switched Off
                 Type: app (0x2)
          Disposition: [enabled, disallowed, notified] (0x9)
           Identifier: 2.com.off.app
 #5:
                 Name: Some Daemon
                 Type: legacy daemon (0x10010)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 16.com.some.daemon
EOF
mk "$HOME/.hid/prog"; agent "$UA" com.fake.hidden "$HOME/.hid/prog"
out=$("$ms" security)
echo "$out" | grep -q "!   Malware definitions (XProtect) were last updated 2020-01-01" || fail "stale XProtect not flagged: $out"
echo "$out" | grep -q "ok  macOS malware scanning (XProtect) is on" || fail "XProtect scanning not shown: $out"
echo "$out" | grep -q "Sneaky  *! no developer on record" || fail "login item with no developer not flagged: $out"
echo "$out" | grep -q "Good Helper\|WeatherMenu\|Other User Item\|Switched Off\|Some Daemon" && fail "flagged a login item it should not: $out"
echo "$out" | grep -q "!   Cron has 1 job set to run" || fail "cron job not flagged: $out"
echo "$out" | grep -q "! hidden or temp folder com.fake.hidden" || fail "program in a hidden folder not flagged: $out"
out=$(XP_DATE=$(date +%Y-%m-%d) XP_BG=disabled "$ms" security)
echo "$out" | grep -q "ok  Malware definitions (XProtect) are current: version 5377" || fail "fresh XProtect not shown: $out"
echo "$out" | grep -q "!   macOS malware scanning (XProtect) is off" || fail "XProtect scanning off not flagged: $out"
out=$("$ms" startup)
echo "$out" | grep -q "Good Helper  *Good Inc." || fail "startup doesn't list login items: $out"
echo "$out" | grep -q "Other User Item\|WeatherMenu\|Switched Off" && fail "startup lists a login item it should not: $out"
rm -rf "$HOME/.hid" "$UA/com.fake.hidden.plist"; stub crontab 'exit 1'; stub sfltool 'exit 1'
"$ms" security | grep -q "ok  None\.$" || fail "no cron jobs not shown"

# --scan: Gatekeeper's verdict per app, ClamAV when installed, VirusTotal only with a key.
stub spctl 'case "$*" in *nosig*) echo "x: rejected"; echo "source=no usable signature" ;; *-a*) echo "x: accepted"; echo "source=Notarized Developer ID" ;; *) echo "assessments enabled" ;; esac'
stub clamscan 'echo "$HOME/Downloads/evil.dmg: Osx.Test FOUND"; echo "some warning"; exit 1'
stub freshclam 'exit 1'
stub curl 'cat > "$root/curl.in"; echo "{\"data\": {\"attributes\": {\"total_votes\": {\"malicious\": 9}, \"last_analysis_stats\": {\"harmless\": 60, \"malicious\": ${VT_BAD:-3}}}}}"'
export root
: > "$calls"
out=$("$ms" security --scan)
echo "$out" | grep "nosig.app" | grep -q "! no usable signature" || fail "app Gatekeeper rejects not flagged: $out"
echo "$out" | grep -q "no usable signature.*Stuck.app" && fail "accepted app flagged: $out"
echo "$out" | grep -q "!   $HOME/Downloads/evil.dmg: Osx.Test FOUND" || fail "ClamAV hit not shown: $out"
echo "$out" | grep -q "some warning" && fail "ClamAV noise shown: $out"
echo "$out" | grep -q "?   Couldn't update them" || fail "failed definitions update not reported: $out"
grep -q "^freshclam --config-file=.*macsweep/freshclam.conf --quiet" "$calls" || fail "definitions not updated before the scan"
echo "$out" | grep -q "Skipped: no API key" || fail "no hint about the VirusTotal key: $out"
grep -q "^curl" "$calls" && fail "looked files up on VirusTotal without a key"
echo "$out" | grep -qi "no malware\|clean bill\|you are safe\|is clean\." && fail "scan claims safety: $out"
stub clamscan 'exit 0'
out=$(MACSWEEP_VT_KEY=sekrit "$ms" security --scan)
echo "$out" | grep -A5 "File scan" | grep -q "ok  Nothing found" || fail "clean ClamAV run not shown: $out"
echo "$out" | grep -q "!   3 scanners on VirusTotal call it malicious" || fail "VirusTotal verdict not shown: $out"
grep -q "sekrit" "$calls" && fail "VirusTotal key passed on the command line"
grep -q "x-apikey: sekrit" "$root/curl.in" || fail "VirusTotal key not sent"
grep "^curl" "$calls" | grep -q "api/v3/files/[0-9a-f]\{64\}$" || fail "lookup not by checksum: $(grep '^curl' "$calls")"
MACSWEEP_VT_KEY=k VT_BAD=0 "$ms" security --scan | grep -q "ok  none of VirusTotal's scanners flag it" || fail "clean VirusTotal verdict not shown"
stub curl 'cat >/dev/null; echo "{\"error\": {\"code\": \"NotFoundError\"}}"'; stub clamscan 'exit 2'
out=$(MACSWEEP_VT_KEY=k "$ms" security --scan)
echo "$out" | grep -q "not known to VirusTotal" || fail "unknown file not reported: $out"
echo "$out" | grep -q "?   ClamAV couldn't finish" || fail "failed ClamAV run read as clean: $out"
stub curl 'cat >/dev/null; echo "{\"error\": {\"code\": \"QuotaExceededError\"}}"'
MACSWEEP_VT_KEY=k "$ms" security --scan | grep -q "?   VirusTotal didn't answer" || fail "VirusTotal error read as a verdict"
"$ms" security --bogus 2>/dev/null && fail "security accepted an unknown option"
rm -f "$root/bin/clamscan" "$root/bin/freshclam" "$root/bin/curl"; stub spctl 'exit 1'

snum() { "$ms" security | awk -v l="$1" 'index($0, l) { print $1 + 0; exit }'; }
: > "$calls"
menu "7\n99\n0\nabc\nb\nq\n" >/dev/null
[ -f "$UA/com.fake.unsigned.plist" ] || fail "bad choice removed an item"
menu "7\n$(snum com.fake.unsigned)\nn\nb\nq\n" >/dev/null
[ -f "$UA/com.fake.unsigned.plist" ] || fail "removed an item after declining"
grep -q "launchctl disable" "$calls" && fail "changed an item after declining"
out=$(menu "7\n$(snum com.fake.real)\ny\nb\nq\n")
[ ! -e "$UA/com.fake.real.plist" ] || fail "item not moved to Trash: $out"
grep -q "launchctl disable gui/$(id -u)/com.fake.real" "$calls" || fail "item not turned off"
[ -f "$nosig" ] || fail "removed the program itself"
echo "$out" | grep -q "still at $nosig" || fail "program location not shown: $out"
out=$(menu "7\n$(snum com.fake.baddaemon)\nb\nq\n")
[ -f "$MACSWEEP_ROOT/Library/LaunchDaemons/com.fake.baddaemon.plist" ] || fail "touched a system-wide item"
echo "$out" | grep -q "sudo rm" || fail "no sudo command for system-wide item: $out"

# Browser cleanup. Only the fake process list here: a real open Chrome would block these tests.
stub ps 'echo "${PS_OUT:-}"'
AS="$HOME/Library/Application Support"
CH="$AS/Google/Chrome"; mkdir -p "$CH/Default"
sqlite3 "$CH/Default/Cookies" "CREATE TABLE cookies(host_key TEXT, name TEXT);
  INSERT INTO cookies VALUES ('.google.com','a'),('accounts.google.com','b'),('.bank.co.uk','c'),
  ('tracker.com','d'),('.evilgoogle.com','e'),('x''y.com','f');"
printf 'profile.info_cache.Default.name=Work\n' > "$CH/Local State"
mkdir -p "$AS/Microsoft Edge/Default"; sqlite3 "$AS/Microsoft Edge/Default/Cookies" "CREATE TABLE other(x TEXT); INSERT INTO other VALUES ('a');"
FF="$AS/Firefox/Profiles/abc.default-release"; mkdir -p "$FF"
sqlite3 "$FF/cookies.sqlite" "CREATE TABLE moz_cookies(host TEXT, name TEXT); INSERT INTO moz_cookies VALUES ('.news.com','a'),('.shop.com','b');"
ck() { sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies"; }
pnum() { menu "8\nb\nq\n" | awk -v l="$1" 'index($0, l) { print $1 + 0; exit }'; }
snum() { menu "8\n$(pnum Work)\nb\nb\nq\n" | awk -v l=". $1 " 'index($0, l) { print $1 + 0; exit }'; }

out=$(menu "8\nb\nq\n")
echo "$out" | grep "Chrome" | grep "Work" | grep -q " 6 cookies" || fail "Chrome profile not listed: $out"
echo "$out" | grep "Firefox" | grep -q "default-release" || fail "Firefox profile not listed: $out"
echo "$out" | grep -q "Manage Website Data" || fail "no Safari pointer: $out"
out=$(menu "8\n$(pnum Work)\nb\nb\nq\n")
echo "$out" | grep "google.com" | grep -v evil | grep -q " 2 " || fail "subdomains not grouped: $out"
echo "$out" | grep -q "bank.co.uk" || fail "country domain grouped wrongly: $out"

out=$(PS_OUT="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" menu "8\n$(pnum Work)\nb\nb\nq\n")
echo "$out" | grep -q "Force quit Google Chrome" || fail "no force quit offer for browser: $out"
echo "$out" | grep -q "cookies by site" && fail "changed cookies while browser open: $out"
menu "8\n$(pnum Edge)\nb\nq\n" | grep -q "doesn't recognise" || fail "unknown format not refused"
[ "$(sqlite3 "$AS/Microsoft Edge/Default/Cookies" "SELECT count(*) FROM other")" = 1 ] || fail "touched unknown format"

menu "8\n$(pnum Work)\n99\nx\nk 99\nb\nb\nq\n" >/dev/null
[ "$(ck)" = 6 ] || fail "bad choice removed cookies"
menu "8\n$(pnum Work)\n$(snum tracker.com)\nn\nb\nb\nq\n" >/dev/null
[ "$(ck)" = 6 ] || fail "removed cookies after declining"
out=$(menu "8\n$(pnum Work)\n$(snum tracker.com)\ny\nb\nb\nq\n" 2>&1)
echo "$out" | grep -q "\\$ sqlite3 .*DELETE FROM cookies" || fail "cookie command not shown: $out"
echo "$out" | grep -q "signed out" || fail "no sign-out warning: $out"
echo "$out" | grep -q "Remove 1 cookie from 1 site:" || fail "wrong plural: $out"
[ "$(ck)" = 5 ] || fail "selected site not removed: $(ck)"

menu "8\n$(pnum Work)\nk $(snum google.com)\nb\nb\nq\n" >/dev/null
grep -qx "google.com" "$AS/macsweep/keep-sites" || fail "keep list not saved"
echo "nosuch.example" >> "$AS/macsweep/keep-sites"   # two lines: macOS awk once choked on this
# Two sites at once: macOS awk rejects a list with a newline passed by -v, which emptied the keep list.
menu "8\n$(pnum Work)\nk $(snum bank.co.uk) $(snum evilgoogle.com)\nb\nb\nq\n" >/dev/null
menu "8\n$(pnum Work)\nu $(snum bank.co.uk) $(snum evilgoogle.com)\nb\nb\nq\n" >/dev/null
grep -qx "google.com" "$AS/macsweep/keep-sites" || fail "un-keeping two sites emptied the keep list"
grep -q "bank\|evil" "$AS/macsweep/keep-sites" && fail "two sites not removed from keep list"
out=$(menu "8\n$(pnum Work)\na\ny\nb\nb\nq\n" 2>&1)
echo "$out" | grep -q "awk:\|Remove 0 cookies" && fail "cookie count wrong for several sites: $out"
[ "$(sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies WHERE host_key LIKE '%google.com' AND host_key NOT LIKE '%evil%'")" = 2 ] || fail "kept site removed"
[ "$(sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies WHERE host_key LIKE '%evil%' OR host_key LIKE '%bank%'")" = 0 ] || fail "all-except-kept missed sites"
[ "$(sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies WHERE host_key = 'x''y.com'")" = 1 ] || fail "odd host name reached SQL"
menu "8\n$(pnum Work)\nu $(snum google.com)\nb\nb\nq\n" >/dev/null
grep -qx "google.com" "$AS/macsweep/keep-sites" && fail "site not removed from keep list"

# Trackers: marked in the list, and "t" removes them and nothing else.
out=$(menu "8\n$(pnum Work)\nt\nb\nb\nq\n")
echo "$out" | grep -q "No known trackers here" || fail "found trackers where there are none: $out"
sqlite3 "$CH/Default/Cookies" "INSERT INTO cookies VALUES ('.doubleclick.net','g'),('ad.doubleclick.net','h'),('.exoclick.com','i'),('.notdoubleclick.net','j');"
before=$(ck)
out=$(menu "8\n$(pnum Work)\nb\nb\nq\n")
echo "$out" | grep " doubleclick.net" | grep -q "tracker" || fail "tracker not marked: $out"
echo "$out" | grep "google.com\|notdoubleclick" | grep -q "tracker" && fail "ordinary site marked as a tracker: $out"
menu "8\n$(pnum Work)\nk $(snum exoclick.com)\nt\ny\nb\nb\nq\n" >/dev/null 2>&1
[ "$(ck)" = $((before - 2)) ] || fail "t removed the wrong cookies: $before -> $(ck)"
[ "$(sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies WHERE host_key LIKE '%doubleclick.net' AND host_key NOT LIKE '%notdouble%'")" = 0 ] || fail "tracker cookies left behind"
[ "$(sqlite3 "$CH/Default/Cookies" "SELECT count(*) FROM cookies WHERE host_key = '.exoclick.com'")" = 1 ] || fail "t removed a kept tracker"
menu "8\n$(pnum Work)\nu $(snum exoclick.com)\nb\nb\nq\n" >/dev/null

menu "8\n$(pnum default-release)\n1\ny\nb\nb\nq\n" >/dev/null
[ "$(sqlite3 "$FF/cookies.sqlite" "SELECT count(*) FROM moz_cookies")" = 1 ] || fail "Firefox cookie not removed"

# A profile with hundreds of sites. Each result must show under the list, next to the prompt: above
# the list it scrolled out of view, and removing trackers looked like it did nothing.
BIG="$CH/Profile 9/Cookies"; mkdir -p "$CH/Profile 9"
fill_big() {
  { echo "DROP TABLE IF EXISTS cookies; CREATE TABLE cookies(host_key TEXT, name TEXT); BEGIN;"
    i=0; while [ $i -lt 400 ]; do i=$((i + 1)); echo "INSERT INTO cookies VALUES ('.site$i.com','a'),('www.site$i.com','b');"; done
    echo "INSERT INTO cookies VALUES ('.doubleclick.net','c'),('ad.doubleclick.net','d'),('.criteo.com','e'); COMMIT;"
  } | sqlite3 "$BIG"
}
big() { sqlite3 "$BIG" "SELECT count(*) FROM cookies"; }
# What is on screen just above the prompt once KEYS are typed in the big profile's menu.
at_prompt() { menu "8\n$n\n$1\nq\n" 2>&1 | tail -n 3; }
fill_big; n=$(pnum "Profile 9")
out=$(at_prompt "t\n"); echo "$out" | grep -q "Cancelled, so nothing was removed" || fail "cancel not shown at the prompt: $out"
[ "$(big)" = 803 ] || fail "Return at the question removed cookies"
out=$(at_prompt "t\ny"); echo "$out" | grep -q "Removed 3 cookies" || fail "tracker result not shown at the prompt: $out"
echo "$out" | grep -q "800 cookies from 400 sites in this profile now" || fail "new total not shown at the prompt: $out"
[ "$(big)" = 800 ] || fail "trackers not removed from a big profile: $(big)"
out=$(at_prompt "t"); echo "$out" | grep -q "No known trackers here" || fail "no-trackers result not shown at the prompt: $out"
out=$(at_prompt "9999"); echo "$out" | grep -q "Not a valid choice" || fail "bad choice not shown at the prompt: $out"
out=$(at_prompt "k 1 2"); echo "$out" | grep -q "Always keeping 2 sites" || fail "keep result not shown at the prompt: $out"
out=$(at_prompt "1\nu 1 2"); echo "$out" | grep -q "No longer keeping 2 sites" || fail "un-keep result not shown at the prompt: $out"
# All sites at once: SQLite refuses a condition more than 1000 terms deep, so this removed nothing from 334 sites up.
out=$(at_prompt "a\ny"); echo "$out" | grep -q "Removed 800 cookies" || fail "could not remove hundreds of sites at once: $out"
[ "$(big)" = 0 ] || fail "remove-all left cookies in a big profile: $(big)"

# A cookie file in use: nothing goes, and the reason is at the prompt.
fill_big
mkfifo "$root/hold"; sqlite3 "$BIG" < "$root/hold" & lock=$!
exec 9> "$root/hold"; echo "BEGIN EXCLUSIVE;" >&9
while sqlite3 "$BIG" "BEGIN IMMEDIATE" 2>/dev/null; do :; done   # until the lock is held
out=$(at_prompt "t\ny" 9>&-); echo "$out" | grep -q "nothing was removed. SQLite said: .*locked" || fail "reason for a failed removal not shown: $out"
exec 9>&-; wait $lock
[ "$(big)" = 803 ] || fail "removed cookies from a locked file"

# A browser that was killed can leave changes in a write-ahead log beside the cookie file. Removal must
# reach those too, and the totals must be right afterwards.
rm -f "$BIG"*
sqlite3 "$root/live" "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE cookies(host_key TEXT, name TEXT);
  INSERT INTO cookies VALUES ('.site1.com','a'),('.doubleclick.net','b'); PRAGMA wal_checkpoint;
  INSERT INTO cookies VALUES ('.site2.com','c'),('ad.doubleclick.net','d');" ".shell cp '$root/live' '$BIG'; cp '$root/live-wal' '$BIG-wal'" >/dev/null
[ -s "$BIG-wal" ] || fail "test setup: no write-ahead log"
out=$(at_prompt "t\ny"); echo "$out" | grep -q "Removed 2 cookies" || fail "trackers in a write-ahead log missed: $out"
echo "$out" | grep -q "2 cookies from 2 sites in this profile now" || fail "total wrong with a write-ahead log: $out"
menu "8\nb\nq\n" | grep "Profile 9" | grep -q " 2 cookies" || fail "profile total wrong with a write-ahead log"
rm -rf "$CH/Profile 9"

# Browser caches: c clears every browser's caches and nothing else.
BC="$HOME/Library/Caches"
mk "$CH/Default/Code Cache/blob"; mk "$BC/Google/Chrome/Default/Cache/blob"; mk "$BC/Firefox/Profiles/abc/cache2/blob"
mk "$AS/Fake Chat/Code Cache/blob"; mk "$BC/com.foo/blob"
menu "8\nc\nn\nb\nq\n" | grep -q " Chrome caches" || fail "browser caches not listed by browser"
[ -f "$CH/Default/Code Cache/blob" ] || fail "cleaned browser caches after declining"
menu "8\nb\nq\n" | grep -q "Clean all browser caches" || fail "no clean-all-caches choice"
menu "8\nc\ny\nb\nq\n" >/dev/null
[ ! -e "$CH/Default/Code Cache/blob" ] && [ ! -e "$BC/Google/Chrome/Default" ] && [ ! -e "$BC/Firefox/Profiles" ] || fail "browser caches not cleared"
[ -f "$AS/Fake Chat/Code Cache/blob" ] && [ -f "$BC/com.foo/blob" ] && [ -f "$CH/Default/Cookies" ] || fail "browser cache clean took other things"
"$ms" clean --dry-run | grep -q "com.apple.Safari" && fail "browsers is part of clean all"

# History: h removes Chromium history files in every profile, and only those.
menu "8\nh\nb\nq\n" | grep -q "history found" || fail "offered to remove history that isn't there"
mk "$CH/Default/History"; mk "$CH/Default/Visited Links"; mk "$CH/Profile 1/History"
mk "$CH/Default/Bookmarks"; mk "$CH/Default/Login Data"; mk "$FF/places.sqlite"; mk "$AS/Fake Chat/Default/History"
menu "8\nh\nn\nb\nq\n" >/dev/null
[ -f "$CH/Default/History" ] || fail "removed history after declining"
out=$(PS_OUT="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" menu "8\nh\ny\nn\nb\nq\n" 2>&1)
[ -f "$CH/Default/History" ] || fail "removed history from an open browser: $out"
echo "$out" | grep -q "left alone" || fail "no word that an open browser was skipped: $out"
out=$(menu "8\nh\ny\nb\nq\n")
echo "$out" | grep -q "rm -f .*History" || fail "history command not shown: $out"
[ ! -e "$CH/Default/History" ] && [ ! -e "$CH/Default/Visited Links" ] && [ ! -e "$CH/Profile 1/History" ] || fail "history not removed"
[ -f "$CH/Default/Bookmarks" ] && [ -f "$CH/Default/Login Data" ] && [ -f "$CH/Default/Cookies" ] || fail "history removal took other browser data"
[ -f "$FF/places.sqlite" ] && [ -f "$AS/Fake Chat/Default/History" ] || fail "history removal reached outside the Chromium browsers"

# Junk categories and cleanup tasks
mk "$HOME/Library/Developer/Xcode/iOS DeviceSupport/17.0/x"
B="$HOME/Library/Application Support/MobileSync/Backup"; mk "$B/abc/Info.plist"
"$ms" scan | grep -q "backups.*not in TOTAL" || fail "backups not shown apart in scan"
"$ms" clean --yes >/dev/null
[ -f "$B/abc/Info.plist" ] || fail "clean all deleted iPhone backups"
[ ! -e "$HOME/Library/Developer/Xcode/iOS DeviceSupport/17.0" ] || fail "device support not cleared"
menu "2\na\ny\nb\nq\n" >/dev/null
[ -f "$B/abc/Info.plist" ] || fail "menu all deleted iPhone backups"
out=$("$ms" clean backups --yes); echo "$out" | grep -q "only copy" || fail "no backup warning"
echo "$out" | grep -q "\$ find .*MobileSync" || fail "clean didn't show its command"
[ ! -e "$B/abc" ] || fail "backups not cleared when named"

app "$A" "Install macOS Test" com.apple.InstallAssistant.macOSTest 1000
"$ms" uninstall "Install macOS Test" --yes >/dev/null
[ ! -e "$A/Install macOS Test.app" ] || fail "macOS installer not removable"

stub sudo '"$@"'
stub brew '[ "$1" = cleanup ] && [ "${2:-}" = -n ] && echo "==> This operation would free approximately 9MB of disk space."; exit 0'
stub xcode-select 'echo "$MACSWEEP_ROOT/XcodeDev"'; mk "$MACSWEEP_ROOT/XcodeDev/usr/bin/simctl"; chmod +x "$MACSWEEP_ROOT/XcodeDev/usr/bin/simctl"
stub xcrun ''
stub docker ''
: > "$calls"
menu "6\n6\nn\n7\nn\n8\nn\nb\nq\n" | grep -q "free approximately 9MB" || fail "Homebrew estimate not shown"
grep -qE "brew cleanup$|simctl delete|docker system" "$calls" && fail "cleanup ran after declining"
menu "6\n6\ny\n7\ny\n8\ny\nb\nq\n" >/dev/null
grep -qx "brew cleanup" "$calls" || fail "brew cleanup not run"
grep -q "xcrun simctl delete unavailable" "$calls" || fail "simulators not cleaned"
grep -q "docker system prune -f" "$calls" || fail "docker not cleaned"
# With Xcode, clean asks it to delete the simulators it can't run. With none, they all go.
SIM="$HOME/Library/Developer/CoreSimulator/Devices"; mk "$SIM/ABC/data"
: > "$calls"
"$ms" clean xcode --dry-run | grep -q "simctl delete unavailable" || fail "simulator cleanup not previewed"
grep -q "simctl delete" "$calls" && fail "dry run deleted simulators"
"$ms" clean xcode --yes >/dev/null
grep -q "xcrun simctl delete unavailable" "$calls" && [ -f "$SIM/ABC/data" ] || fail "clean xcode should leave simulators to Xcode"
stub xcode-select 'exit 2'
"$ms" clean xcode --yes >/dev/null
[ ! -e "$SIM/ABC" ] && [ -d "$SIM" ] || fail "simulators kept though no Xcode is installed"
mk "$SIM/ABC/data"; app "$A" Xcode-beta com.apple.dt.Xcode 10
"$ms" clean xcode --yes >/dev/null; [ -f "$SIM/ABC/data" ] || fail "simulators cleared though an Xcode is installed"
rm -rf "$A/Xcode-beta.app" "$SIM"
: > "$calls"
menu "6\n7\nb\nq\n" | grep -q "Xcode isn't installed" || fail "missing Xcode not reported"
grep -q xcrun "$calls" && fail "ran xcrun without Xcode"

# Performance check
stub sysctl 'case "$2" in
  kern.memorystatus_vm_pressure_level) echo 2 ;;
  vm.swapusage) echo "total = 4096.00M  used = 2048.50M  free = 2047.50M  (encrypted)" ;;
  kern.boottime) echo "{ sec = $(( $(date +%s) - 20 * 86400 )), usec = 0 } Mon Nov  2 08:13:22 2026" ;;
esac'
stub pmset 'echo "CPU_Speed_Limit = 70"'
export PS_OUT=" 50.0 /Applications/Foo Bar.app/Contents/MacOS/Foo Bar
 30.0 /Applications/Foo Bar.app/Contents/Frameworks/Helper (Renderer).app/Contents/MacOS/Helper (Renderer)
 10.0 /usr/sbin/bard"
out=$("$ms" performance)
echo "$out" | grep -q "80.0%  Foo Bar" || fail "helpers not grouped under their app: $out"
echo "$out" | grep -q "Helper" && fail "helper listed on its own: $out"
echo "$out" | grep -q "10.0%  bard" || fail "plain process missing: $out"
echo "$out" | grep -q "!   Memory pressure is high" || fail "pressure not flagged: $out"
echo "$out" | grep -q "!   Using 2.0G of swap" || fail "swap not flagged: $out"
echo "$out" | grep -q "!   Running hot" || fail "heat not flagged: $out"
echo "$out" | grep -q "20 days ago" || fail "uptime not shown: $out"
echo "$out" | grep -q "disk free\|free. macOS" || fail "disk not shown: $out"
stub sysctl 'exit 1'; stub pmset 'exit 1'
out=$("$ms" performance)
echo "$out" | grep -q "?   Couldn't read memory pressure" || fail "unreadable pressure shown as fine: $out"
echo "$out" | grep -q "?   Couldn't read the temperature" || fail "unreadable heat shown as fine: $out"
menu "9\n\nq\n" | grep -q "Using the most memory" || fail "menu performance missing"
unset PS_OUT

# Tweaks
store="$root/defaults"; : > "$store"; export store
stub defaults 'case "$1" in
  read) v=$(grep -F "$2 $3=" "$store" | tail -n 1 | cut -d= -f2-); [ -n "$v" ] || exit 1
        case "$v" in true) v=1 ;; false) v=0 ;; esac; echo "$v" ;;
  write) grep -vF "$2 $3=" "$store" > "$store.new"; mv "$store.new" "$store"; echo "$2 $3=$5" >> "$store" ;;
  delete) grep -qF "$2 $3=" "$store" || exit 1; grep -vF "$2 $3=" "$store" > "$store.new"; mv "$store.new" "$store" ;;
esac'
stub killall ''
stub sysctl '[ "$1" = -n ] && echo "${THROTTLE:-1}"; exit 0'
tnum() { menu "10\nb\nq\n" | awk -v l="$1" 'index($0, l) { print $1 + 0; exit }'; }
echo "com.apple.finder ShowPathbar=true" >> "$store"
out=$(menu "10\nb\nq\n")
echo "$out" | grep "path bar" | grep -q " on " || fail "existing setting not shown as on: $out"
echo "$out" | grep "hidden files" | grep -q " off " || fail "unset tweak not shown as off: $out"
echo "$out" | grep -q "Gatekeeper" || fail "security note missing"
: > "$calls"
menu "10\n$(tnum "hidden files")\nn\nb\nq\n" >/dev/null
grep -q "defaults write" "$calls" && fail "changed a setting after declining"
out=$(menu "10\n$(tnum "hidden files")\ny\nb\nq\n")
grep -q "defaults write com.apple.finder AppleShowAllFiles -bool true" "$calls" || fail "tweak not written"
echo "$out" | grep -q "  \\$ defaults write com.apple.finder AppleShowAllFiles -bool true" || fail "tweak command not shown: $out"
grep -q "killall Finder" "$calls" || fail "Finder not restarted"
menu "10\n$(tnum "Dock appears")\ny\nb\nq\n" >/dev/null
grep -q "defaults write com.apple.dock autohide-delay -float 0" "$calls" || fail "float tweak not written"
menu "10\n$(tnum "Dock appears")\nb\nq\n" | grep "Dock appears" | grep -q " on " || fail "float tweak not read back as on"
menu "10\n$(tnum "hidden files")\ny\nb\nq\n" >/dev/null
grep -q "defaults delete com.apple.finder AppleShowAllFiles" "$calls" || fail "default not restored"
grep -qF "AppleShowAllFiles=" "$store" && fail "tweak still set after restoring"
menu "10\n99\nx\n0\nb\nq\n" | grep -q "Not a valid choice" || fail "bad tweak choice not rejected"
menu "10\n$(tnum "Time Machine")\ny\nb\nq\n" >/dev/null
grep -q "sudo sysctl debug.lowpri_throttle_enabled=0" "$calls" || fail "Time Machine not sped up"
THROTTLE=0 menu "10\n$(tnum "Time Machine")\ny\nb\nq\n" >/dev/null
grep -q "sudo sysctl debug.lowpri_throttle_enabled=1" "$calls" || fail "Time Machine not put back"

# Duplicate files and battery
D="$HOME/Dupes"; mkdir -p "$D/Pics.photoslibrary" "$L/Caches"
head -c 1500000 /dev/zero > "$D/a.bin"; cp "$D/a.bin" "$D/b copy.bin"; ln "$D/a.bin" "$D/hardlink.bin"
{ printf x; head -c 1499999 /dev/zero; } > "$D/same-size-different.bin"
cp "$D/a.bin" "$D/Pics.photoslibrary/inside.bin"; cp "$D/a.bin" "$L/Caches/lib-copy.bin"
out=$("$ms" dupes "$D" --min 1)
echo "$out" | grep -q "2 copies of" || fail "duplicates not grouped: $out"
echo "$out" | grep -q "b copy.bin" || fail "copy missing: $out"
echo "$out" | grep -q "hardlink.bin" && fail "hard link counted as a copy: $out"
echo "$out" | grep -q "different" && fail "different contents matched: $out"
echo "$out" | grep -q "photoslibrary" && fail "looked inside a library: $out"
"$ms" dupes --min 1 | grep -q "lib-copy" && fail "looked inside ~/Library"
"$ms" dupes "$D" --min x 2>/dev/null && fail "accepted bad --min"
stub cksum 'echo "1 0"'   # every file "collides", so only the byte check can tell them apart
"$ms" dupes "$D" --min 1 | grep -q "different" && fail "trusted a checksum match without comparing bytes"
rm "$root/bin/cksum"
menu "3\n2\n$D\n1\n1\n1\nn\nb\nb\nq\n" >/dev/null
[ -f "$D/b copy.bin" ] || fail "removed a copy after declining"
out=$(menu "3\n2\n$D\n1\n1\n2\ny\nb\nb\nq\n")
[ ! -e "$D/a.bin" ] && [ -f "$D/b copy.bin" ] || fail "kept the wrong copy: $out"
[ -f "$D/hardlink.bin" ] || fail "removed the hard link"
echo "$out" | grep -q "Moved 1 to the Trash" || fail "no result: $out"
echo "$out" | grep -q "No duplicate files" || fail "group not cleared after cleanup: $out"

stub sysctl 'exit 1'; stub pmset 'exit 1'
stub system_profiler 'printf "Power:\n    Battery Information:\n          Cycle Count: 900\n          Condition: Service Recommended\n          Maximum Capacity: 72%%\n"'
"$ms" performance | grep -q "!   Battery: Service Recommended, 72%" || fail "worn battery not flagged"
stub system_profiler 'printf "Power:\n    Battery Information:\n          Cycle Count: 53\n          Condition: Normal\n          Maximum Capacity: 95%%\n"'
"$ms" performance | grep -q "ok  Battery is normal: 95%" || fail "good battery not shown"
stub system_profiler 'printf "Power:\n    AC Charger Information:\n"'
"$ms" performance | grep -q "Battery" && fail "battery shown on a Mac without one"

# Leftovers: why each is listed, recently changed ones marked and left alone, and a name filter.
# A tab in a name must not get the path listed cut short, where it would name another file.
mkdir -p "$A/Tab"$'\t'"Folder" "$A/Half"$'\t'"x.app"; mk "$L/Caches/com.tabgone.app"$'\t'"x/keep"; mk "$L/Tabgone"$'\t'"x/keep"; mk "$L/Caches/com.tabgone.real/x"
out=$("$ms" leftovers --yes 2>&1 || true)   # also clears whatever earlier tests left
echo "$out" | grep -q "/Tab$\|/Half$\|com.tabgone.app$\|/Tabgone$" && fail "listed a path cut at a tab: $out"
[ -d "$A/Tab"$'\t'"Folder" ] && [ -d "$A/Half"$'\t'"x.app" ] && [ -f "$L/Caches/com.tabgone.app"$'\t'"x/keep" ] && [ -f "$L/Tabgone"$'\t'"x/keep" ] || fail "removed an item with a tab in its name"
[ ! -e "$L/Caches/com.tabgone.real" ] || fail "tab check hid an ordinary leftover"
unset MACSWEEP_RECENT_DAYS
mk "$L/Caches/com.oldgone.thing/x"; find "$L/Caches/com.oldgone.thing" -exec touch -t 202001010000 {} +
mk "$L/Caches/com.newgone.thing/x"; mk "$L/Caches/com.newgone.other/x"
out=$("$ms" leftovers </dev/null 2>&1 || true)
echo "$out" | grep -q "2020-01-01   $L/Caches/com.oldgone.thing$" || fail "old leftover not dated or marked recent: $out"
echo "$out" | grep -q "\*  $L/Caches/com.newgone.thing$" || fail "recent leftover not marked: $out"
echo "$out" | grep -q "its maker has no app installed" || fail "no reason shown: $out"
"$ms" leftovers --yes >/dev/null
[ ! -e "$L/Caches/com.oldgone.thing" ] || fail "old leftover not removed"
[ -e "$L/Caches/com.newgone.thing" ] && [ -e "$L/Caches/com.newgone.other" ] || fail "--yes took a recently changed leftover"
"$ms" leftovers caches --yes | grep -q 'No leftovers of removed apps found with "caches"' || fail "name filter matched a parent folder"
"$ms" leftovers NEWGONE.thing --yes >/dev/null
[ ! -e "$L/Caches/com.newgone.thing" ] || fail "named recent leftover not removed"
[ -e "$L/Caches/com.newgone.other" ] || fail "name filter removed an item it did not match"
menu "4\n3\na\ny\nb\nb\nq\n" >/dev/null
[ -e "$L/Caches/com.newgone.other" ] || fail "menu's all removed a recently changed item"
n=$("$ms" leftovers </dev/null 2>&1 | sed -n 's/^ *\([0-9]*\)\..*com\.newgone\.other$/\1/p')
menu "4\n3\n$n\ny\nb\nb\nq\n" >/dev/null; [ ! -e "$L/Caches/com.newgone.other" ] || fail "menu could not remove a picked recent item"
"$ms" leftovers --bogus 2>/dev/null && fail "leftovers accepted an unknown option"

# Scan: one list of what the other checks found, each entry leading to the place that deals with it.
mk "$L/Caches/com.scangone.thing/x" 120000000
stub sysctl '[ "$2" = kern.boottime ] && echo "{ sec = $(( $(date +%s) - 20 * 86400 )), usec = 0 }"'
stub brew '[ "$1" = outdated ] && echo "git (2.1) < 2.2"'
stub mas ':'   # a real mas on the Mac running the tests would add its own updates
export MACSWEEP_BIG_MB=2
: > "$calls"
out=$("$ms" scan --all 2>/dev/null)
echo "$out" | grep -q "Free 1[0-9][0-9]\..M of junk" || fail "scan misses the junk: $out"
echo "$out" | grep -q "files bigger than 2.0M" || fail "scan misses large files: $out"
echo "$out" | grep -q "Remove [0-9]* leftovers* of apps" || fail "scan misses the leftover: $out"
echo "$out" | grep -q "Install 2 updates" || fail "scan miscounts updates: $out"
echo "$out" | grep -q "Security: [0-9]* things worth a look" || fail "scan misses security findings: $out"
echo "$out" | grep -q "Last restarted 20 days ago" || fail "scan misses performance findings: $out"
echo "$out" | grep -q "ok  \|?  " && fail "scan lists things that need nothing done: $out"
[ -f "$L/Caches/com.scangone.thing/x" ] || fail "scan removed something"
grep -qE "brew upgrade|launchctl disable|defaults write" "$calls" && fail "scan changed something"
"$ms" scan --bogus 2>/dev/null && fail "scan accepted an unknown option"
rnum() { echo "$out" | awk -v l="$1" 'index($0, l) { print $1 + 0; exit }'; }
out=$(menu "1\n99\n0\nx\nb\nq\n" 2>/dev/null)
echo "$out" | grep -q "  1. Scan" || fail "Scan is not the first choice: $out"
echo "$out" | grep -q "Not a valid choice" || fail "bad scan choice not rejected: $out"
[ "$(echo "$out" | grep -c "Recommended")" = 4 ] || fail "a bad choice should show the same list again without rescanning: $out"
[ "$(menu "1\nr\nb\nq\n" 2>&1 | grep -c "Scanning your Mac")" = 2 ] || fail "r did not scan again"
menu "1\n$(rnum "bigger than")\n\nb\nq\n" 2>/dev/null | grep -q "big.bin" || fail "scan's large files entry does not list them"
menu "1\n$(rnum "Install ")\n\nb\nq\n" 2>/dev/null | grep -q "git (2.1)" || fail "scan's updates entry does not list them"
menu "1\n$(rnum "Security: ")\nb\nb\nq\n" 2>/dev/null | grep -q "Firewall is off" || fail "scan's security entry does not open the check"
menu "1\n$(rnum "Last restarted")\n\nb\nq\n" 2>/dev/null | grep -q "Using the most memory" || fail "scan's performance entry does not open the check"
n=$("$ms" leftovers </dev/null 2>&1 | sed -n 's/^ *\([0-9]*\)\..*com\.scangone\.thing$/\1/p')
menu "1\n$(rnum "Remove ")\n$n\nn\nb\nb\nq\n" 2>/dev/null >/dev/null; [ -e "$L/Caches/com.scangone.thing" ] || fail "scan removed a leftover after declining"
menu "1\n$(rnum "Remove ")\n$n\ny\nb\nb\nq\n" 2>/dev/null >/dev/null; [ ! -e "$L/Caches/com.scangone.thing" ] || fail "scan's leftovers entry could not remove one"
mk "$L/Caches/junk/x" 120000000
menu "1\n$(rnum "of junk")\n1\ny\nb\nb\nq\n" 2>/dev/null >/dev/null; [ ! -e "$L/Caches/junk" ] || fail "scan's junk entry could not clean"

echo "all tests passed"
