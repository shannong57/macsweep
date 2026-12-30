#!/usr/bin/env bash
# Installs real packages on this Mac and removes them with macsweep: the parts test.sh can only
# imitate (installer records, sudo, System Events, launchd). For throwaway Macs only.
set -eu
[ "${GITHUB_ACTIONS:-}" = true ] || [ "${MACSWEEP_E2E:-}" = 1 ] || { echo "e2e.sh installs and removes software on this Mac. Set MACSWEEP_E2E=1 to run it anyway."; exit 1; }
here=$(cd "$(dirname "$0")" && pwd); ms="$here/macsweep"
w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
here_now() { [ -e "$1" ] || [ -L "$1" ]; }

plist() {  # plist FILE KEY VALUE...
  local f="$1"; shift; mkdir -p "$(dirname "$f")"; plutil -create xml1 "$f"
  while [ $# -gt 0 ]; do plutil -insert "$1" "$2" "$3" "$f"; shift 3; done
}
file() { mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\nsleep 600\n' > "$1"; chmod 755 "$1"; }

# An app with everything an installer can leave behind, from an ID no real maker uses.
build() {
  local r="$w/root"; rm -rf "${w:?}/root"
  plist "$r/Applications/Mse Dummy.app/Contents/Info.plist" CFBundleIdentifier -string com.mse2e.dummy CFBundleName -string "Mse Dummy" \
    CFBundleExecutable -string dummy CFBundlePackageType -string APPL CFBundleShortVersionString -string 1.0
  file "$r/Applications/Mse Dummy.app/Contents/MacOS/dummy"
  file "$r/Library/PrivilegedHelperTools/com.mse2e.dummy.helper"
  plist "$r/Library/LaunchDaemons/com.mse2e.dummy.helper.plist" Label -string com.mse2e.dummy.helper Program -string /opt/msedummy/bin/daemon RunAtLoad -bool true
  file "$r/opt/msedummy/bin/daemon"; file "$r/opt/msedummy/share/deep/a file"
  file "$r/usr/local/bin/msedummy"; file "$r/usr/local/bin/mse-shared"
  file "$r/usr/local/lib/msedummy/one"; file "$r/usr/local/lib/msedummy/two"
  mkdir -p "$r/private/etc/paths.d"; echo /opt/msedummy/bin > "$r/private/etc/paths.d/msedummy"
  pkgbuild --quiet --root "$r" --identifier com.mse2e.dummy.pkg --version 1 --ownership recommended "$w/dummy.pkg"
  # A command line tool from someone else. It has no app, and installs one of the same files.
  rm -rf "${w:?}/tool"; file "$w/tool/bin/mse-shared"; file "$w/tool/bin/mse-other"
  pkgbuild --quiet --root "$w/tool" --install-location /usr/local --identifier org.msother.tool --version 1 "$w/tool.pkg"
}
put() {
  sudo installer -pkg "$w/dummy.pkg" -target / >/dev/null; sudo installer -pkg "$w/tool.pkg" -target / >/dev/null
  [ -d "/Applications/Mse Dummy.app" ] && [ -f /opt/msedummy/bin/daemon ] || fail "test package didn't install"
  # Finder asks for a password, in a window, before it bins an app that root owns. Nobody can type it here.
  sudo chown -R "$(id -un)" "/Applications/Mse Dummy.app"
  sudo launchctl bootstrap system /Library/LaunchDaemons/com.mse2e.dummy.helper.plist
  osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/Mse Dummy.app", hidden:false}' >/dev/null
}
logins() { osascript -e 'tell application "System Events" to get the name of every login item'; }
# Everything on this Mac that isn't ours must come through unchanged.
snapshot() {
  { pkgutil --pkgs | grep -v mse2e | sort
    find /usr/local /opt /private/etc -maxdepth 4 ! -path "*msedummy*" ! -path "*/bin/mse-*" ! -path "/opt/hca*" ! -path "/opt/runner-cache*" 2>/dev/null | sort
    find /Library/LaunchDaemons /Library/LaunchAgents /Library/PrivilegedHelperTools /Applications -maxdepth 1 ! -iname "*mse*" | sort; } 2>/dev/null
}
gone() {
  local p
  for p in "/Applications/Mse Dummy.app" /Library/LaunchDaemons/com.mse2e.dummy.helper.plist /Library/PrivilegedHelperTools/com.mse2e.dummy.helper \
           /opt/msedummy /usr/local/bin/msedummy /usr/local/lib/msedummy /private/etc/paths.d/msedummy; do
    ! here_now "$p" || fail "$1 left $p"
  done
  here_now /usr/local/bin/mse-shared && here_now /usr/local/bin/mse-other && [ -d /usr/local/bin ] && [ -d /opt ] || fail "$1 took another package's file"
  case "$(logins)" in *"Mse Dummy"*) fail "$1 left the login item" ;; esac
  ! sudo launchctl print system/com.mse2e.dummy.helper >/dev/null 2>&1 || fail "$1 left the background job running"
  ! pkgutil --pkg-info com.mse2e.dummy.pkg >/dev/null 2>&1 || fail "$1 left the installer record"
  snapshot > "$w/after"; diff "$w/before" "$w/after" || fail "$1 changed something that isn't the test app's"
}

build
# Shared folders the package would otherwise create. macsweep leaves those, so they are part of the "before".
sudo mkdir -p /usr/local/lib /usr/local/bin /Library/PrivilegedHelperTools
sudo installer -pkg "$w/tool.pkg" -target / >/dev/null; snapshot > "$w/before"
echo "== uninstall, dry run"; put
"$ms" uninstall "Mse Dummy" --dry-run | tee "$w/out"
for p in /opt/msedummy /usr/local/bin/msedummy /usr/local/lib/msedummy /private/etc/paths.d/msedummy "Open at Login list: Mse Dummy"; do grep -q "$p" "$w/out" || fail "dry run doesn't list $p"; done
[ -f /usr/local/bin/msedummy ] || fail "dry run removed a file"
echo "== uninstall"
"$ms" uninstall "Mse Dummy" --yes; gone uninstall
echo "== leftovers, after the app went to the Trash by hand"; put
rm -rf ~/.Trash/"Mse Dummy"*; sudo mv "/Applications/Mse Dummy.app" ~/.Trash/
export MACSWEEP_RECENT_DAYS=0
time "$ms" leftovers </dev/null 2>&1 | tee "$w/out" || true
grep -q "com.mse2e.dummy.pkg\|LaunchDaemons/com.mse2e" "$w/out" && fail "listed files the helper's startup job still runs"
grep -q "/Applications/Utilities\|org.msother.tool\|com.amazon.aws\|org.python\|powershell" "$w/out" && fail "listed an installed tool"
sudo launchctl bootout system/com.mse2e.dummy.helper; sudo rm /Library/LaunchDaemons/com.mse2e.dummy.helper.plist
"$ms" leftovers "dummy" --yes; gone leftovers
rm -rf ~/.Trash/"Mse Dummy"*; sudo rm -f /usr/local/bin/mse-shared /usr/local/bin/mse-other; sudo pkgutil --forget org.msother.tool >/dev/null
echo "e2e passed"
