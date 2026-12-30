# macsweep

Clean up and look after your Mac from a simple terminal menu: clear junk, find large files, uninstall apps, check for updates, manage startup items and run maintenance tasks. One Bash script, no dependencies.

Run `macsweep` and pick from the menu. There are no commands to remember.

```
$ macsweep

  macsweep — Mac cleanup            Disk: 182.0G free of 994.0G

  1. Scan                   (check the whole Mac and recommend what to do)
  2. Clean up junk          (caches, logs, Trash, Xcode, dev and app caches)
  3. Large and duplicate files
  4. Applications           (uninstall, leftovers, updates)
  5. Startup items
  6. Maintenance
  7. Security check
  8. Browser cleanup        (cookies, caches, history)
  9. Performance check
 10. Tweaks                 (hidden settings)
  q  Quit

Choose: 1

  Scanning your Mac. This can take a few minutes...

  Recommended
   1. Free 21.3G of junk (caches, logs, Trash, Xcode, dev and app caches)
   2. Look over 6 files bigger than 1.0G in your home folder
   3. Remove 4 leftovers of apps that are no longer installed
   4. Install 3 updates (Homebrew, App Store, macOS)
   5. Security: 2 things worth a look
   6. Last restarted 20 days ago. A restart clears memory that builds up over time.

Look at which? (number, r to scan again, b to go back): 1
```

Every list works the same way: type a number, confirm, and you return to that menu. `b` goes back and `q` quits from anywhere.

## Install

With Homebrew:

```sh
brew install shannong57/tap/macsweep
```

Installed it with the older two-step tap? Switch with `brew uninstall macsweep && brew untap shannong57/macsweep`, then run the line above.

Or without it:

```sh
curl -fsSL https://raw.githubusercontent.com/shannong57/macsweep/main/macsweep -o /usr/local/bin/macsweep
chmod +x /usr/local/bin/macsweep
```

Or clone the repo and put `macsweep` anywhere on your `PATH`.

## What's in the menu

- **Scan:** check the whole Mac in one go and get a short list of what's worth doing: junk to clear, very large files, leftovers of removed apps, updates, security findings and performance problems. Pick a number to go to the part of the menu that deals with it. The scan itself changes nothing, and things that need no attention aren't listed.
- **Clean up junk:** pick which categories to clear.
- **Large and duplicate files:** list the 20 largest files in a folder, or find files with identical contents and pick which copy to keep. The other copies go to the Trash. Matches are checked byte for byte. `~/Library`, the Trash, cloud-only files, and the insides of apps, photo libraries and other packages are skipped.
- **Applications:** uninstall an app along with everything it left behind, clean up after apps that are already gone, or see what's outdated across Homebrew, the App Store (needs the free `mas` tool) and macOS. Updates are report only, and apps that update themselves, like Chrome or Zoom, aren't covered.
- **Startup items:** see what launches in the background and who signed it. `!` marks programs that are unsigned, damaged or missing. Login items stay in System Settings.
- **Maintenance:** flush DNS, rebuild Spotlight, remove Time Machine local snapshots, fix duplicate "Open With" entries, check the startup disk, and clean up Homebrew, unavailable Xcode simulators and Docker.
- **Security check:** see whether Gatekeeper, System Integrity Protection, FileVault and the firewall are on, and flag configuration profiles, unsigned apps and suspect startup items. You can turn off a flagged startup item and move it to the Trash. This is not a malware scan: it checks settings and signatures only.
- **Browser cleanup:** remove cookies site by site in Chrome, Edge, Brave, Arc, Vivaldi and Firefox, and keep a list of sites to always keep, such as your bank and email. Known ad and tracking networks are marked `tracker`, and `t` removes all of them at once; the built-in list covers the common ones, not every tracker. The browser must be closed. Removed cookies sign you out of those sites and can't be restored. `c` cleans the caches of every browser at once, Safari included (the same as `macsweep clean browsers`). `h` removes all browsing history from Chrome, Edge, Brave, Arc and Vivaldi, in every profile: the pages you visited, the downloads list and address bar suggestions. That can't be undone, the browser must be closed, and history synced to your account stays there until you clear it in the browser. Passwords and bookmarks are never touched. Safari cookies and Safari and Firefox history aren't supported: use Safari > Settings > Privacy > Manage Website Data and the browser's History menu.
- **Performance check:** the apps using the most CPU and memory right now, plus memory pressure, swap, overheating, free disk space, time since the last restart and battery health. Report only.
- **Tweaks:** turn hidden macOS settings on or off: no `.DS_Store` files on network drives, an instant Dock, fewer animations, hidden files and the path bar in Finder, and faster Time Machine backups until the next restart. Each shows whether it's on, and turning it off puts back Apple's default. Turning off Gatekeeper or System Integrity Protection is left out on purpose.

## Commands for scripts

Everything in the menu that can run unattended also has a direct command.

| Command | What it does |
|---|---|
| `macsweep` | Open the menu. Without a terminal, it runs `scan` instead |
| `macsweep scan` | Show reclaimable space per category |
| `macsweep scan --all` | Check the whole Mac and list what's worth doing (report only) |
| `macsweep clean [CATEGORY...]` | Delete junk, asking first. `--dry-run` previews, `--yes` skips the prompt. App and browser caches show as one line per app or browser; `--verbose` lists every folder |
| `macsweep big [PATH] [--min MB]` | List the 20 largest files (report only, never deletes) |
| `macsweep dupes [PATH] [--min MB]` | List files with identical contents (report only, never deletes) |
| `macsweep uninstall APP [--yes]` | Remove an app and everything it left behind. `--dry-run` shows what would go and removes nothing |
| `macsweep leftovers [NAME] [--yes]` | Remove what already-removed apps left behind. Each item shows why it is listed and when it last changed. `NAME` keeps only items with it in their name. Items changed in the last 30 days are marked `*` and stay in place unless named (`MACSWEEP_RECENT_DAYS` changes the 30) |
| `macsweep security [--scan]` | Report on security settings, Apple's malware protection (XProtect), app signatures, startup and login items and cron jobs. `--scan` is slower: it also asks Gatekeeper about every app, scans apps, Downloads and startup folders with ClamAV if installed (`brew install clamav`), and looks up flagged files on VirusTotal if `MACSWEEP_VT_KEY` holds your API key. Only that lookup sends anything off your Mac: the files' checksums. Neither is a full malware scanner |
| `macsweep performance` | Report what's using CPU, memory and disk right now |
| `macsweep updates` | List what's outdated (report only) |
| `macsweep startup` | List startup items |
| `macsweep startup enable\|disable LABEL` | Turn one of the startup agents on or off |

| Category | Cleared |
|---|---|
| `caches` | `~/Library/Caches` |
| `logs` | `~/Library/Logs` |
| `trash` | `~/.Trash` |
| `xcode` | `~/Library/Developer/Xcode/DerivedData`, `~/Library/Developer/CoreSimulator/Caches`, and the `DeviceSupport` folders in `~/Library/Developer/Xcode`. Xcode rebuilds these when needed. It also asks Xcode to delete the simulators it can no longer run (`xcrun simctl delete unavailable`). If no Xcode is installed at all, every simulator in `~/Library/Developer/CoreSimulator/Devices` is cleared, since nothing can run them |
| `devcaches` | `~/.npm/_cacache`, `~/.gradle/caches`, `~/.cache` |
| `appcaches` | Cache folders that Chrome, Slack, Notion and other Chromium or Electron apps keep in `~/Library/Application Support` (`Cache`, `Code Cache`, `GPUCache`, `CacheStorage` and similar). Logins, history and settings stay. The apps rebuild these, so they start slower once afterwards |
| `browsers` | Only the browsers' caches: Chrome, Edge, Brave, Arc, Vivaldi, Firefox and Safari. Only when named: a plain `macsweep clean` already covers them through `caches` and `appcaches`. This is what `c` in Browser cleanup runs |
| `backups` | `~/Library/Application Support/MobileSync/Backup`: iPhone and iPad backups. Only cleaned when you pick it, never by "clean all". They may be the only copy of a device and are deleted, not moved to the Trash |

## Safety

- Only clears the *contents* of the folders above. The folders themselves stay.
- Refuses any target that is a symlink or resolves outside your home folder. Symlinks inside a target are removed, but the files they point to are not.
- Asks before deleting. Without a terminal it refuses unless you pass `--yes`.
- Apps rebuild their caches, so the first launch afterwards may be slower.
- Uninstalling moves the app and its files in your home folder to the Trash, so Finder's Put Back can restore them until you empty it. If the app is running, it offers to force quit it first (unsaved work in it is lost; with `--yes` it refuses instead). It refuses Apple's own apps, like Pages, except Xcode and old macOS installers. Xcode from the App Store belongs to the system, so Finder may ask for an admin password. Its simulators and archived builds in `~/Library/Developer` stay in place, and the uninstaller shows their size. Its files are matched on the app's ID (alone, or with a helper name, team ID or file ending around it) and on its exact name. Files named after another installed app are never taken, even when its ID starts the same way. When the app is the last one installed from its maker, everything under the maker's part of the ID goes too (`com.dropbox.*` along with `com.dropbox.client`); the uninstaller says so before you confirm. A folder directly in `~/Library` goes too when it is named exactly like the app, or like the maker's part of the ID (`~/Library/Roblox` for `com.roblox.*`) and this is the maker's last app. The folders macOS keeps there itself (`Mail`, `Fonts`, `Preferences` and the rest) and Apple's are never matched this way. Afterwards it lists items that only have a similar name and lets you pick which of those to remove. None are removed unless you pick them, and with `--yes` they are only listed.
- Leftovers of removed apps are files in `~/Library` and `/Library` named after an app ID whose maker (the `com.example` part) has no app installed, plus folders in Applications that no longer hold a working app, plus installer records whose files are all gone or whose app is, and login items whose app is gone. A removed app whose maker still has another app installed is listed too, when macOS kept a window or recent-documents record showing it was an app and no installed app carries that ID inside it. A shared group container is listed when the app that created it, and the maker in its own name, are both gone. Apple's files and launch agents whose program still exists are never listed, and neither is anything whose maker's name is part of an installed app's name or ID (`com.dropbox.*` while Dropbox is installed), or anything whose ID has, as one of its dot-separated parts, the name or maker of an installed app that isn't Apple's (`com.pinterest.PINDiskCache.Mailbutler` while Mailbutler is installed). In `/Library`, a maker with a background job whose program still exists counts as installed, so drivers and VPNs without an app are left alone. Items in your home folder go to the Trash. Items in `/Library` and installer records need your admin password and are removed for good; the list says so before you confirm. A folder named only by the app's name is listed when it matches the name in such an ID (`CleanMyMac_5_HealthMonitor` for `com.macpaw.CleanMyMac5.HealthMonitor`) and no installed app has that name. A folder directly in `~/Library` is listed when its name is the maker's part of such an ID (`~/Library/Roblox` for `com.roblox.*`), unless macOS keeps a folder of that name there itself or a background job still runs from inside it. App bundles inside `~/Library`, like an updater or a copy an app unpacked in its own folder, don't count as installed apps, except in `~/Library/Developer` and the cloud storage folders. Leftovers from a maker that still has another app installed aren't found.
- The uninstaller also removes what the app put outside your home folder: its startup jobs, helper tools and files in `/Library`. These are listed before you confirm, need your admin password, and are deleted for good instead of going to the Trash. It then clears the app's privacy permissions, its installer records and its Dock icon.
- Files an app's installer put outside the Library folders, in `/usr/local`, `/opt` and the add-on folders of `/etc` (`paths.d`, `manpaths.d`, `sudoers.d`, `newsyslog.d`, `resolver`), go too, in both uninstall and leftovers. They are read from the record macOS keeps of each installer package, listed before you confirm, and deleted for good with your admin password. Its folders there go only once they are empty. A file stays when another package installed it too, when it now belongs to Homebrew, MacPorts or another app, or when a startup job still uses the package. So does everything of a package whose record names another app that is still there. The uninstaller lists what its installer put elsewhere and stays, and keeps the record until nothing on it is left.
  - Uninstalling a maker's last app doesn't take the maker's other packages, since one can be a tool of its own (the AWS CLI is Amazon's, like Kindle). They are offered at the end and only go when picked.
  - Leftovers lists such files only when the package's own record shows it installed an app that is gone. Command line tools that never had one, like Go or the AWS CLI, are never listed.
- Login items: uninstall takes the app off the Open at Login list, and leftovers finds entries there whose app is gone. macOS asks once whether your terminal may control System Events for this. Background items that an app registers by itself, the other list in System Settings > General > Login Items & Extensions, can't run without the app, but macOS lets no script remove one. If one is still shown, turn it off there.
- Uninstall and leftovers write what they removed to `~/Library/Application Support/macsweep/removed.log`: one line per item, marked `trash`, `deleted`, `forgot` (an installer record) or `login` (a login item). For files that skip the Trash it is the only record.
- A few traces can't be removed this way: passwords the app saved in your keychain, its App Store purchase record, and data it kept in a folder named after neither the app's file name, the name the app calls itself (`Code` for Visual Studio Code), nor its maker.
- System-wide startup daemons are never changed for you. You get the `sudo` command instead.
- Turning a startup item off can be reversed from the same menu. Removing Time Machine snapshots can't be undone, so the menu says so first.

macOS protects some folders, `~/.Trash` included. To clean them, give your terminal **Full Disk Access** in System Settings → Privacy & Security.

## Tests

```sh
./test.sh
```

The tests run against a temporary fake home folder with stand-ins for the macOS tools, so they touch nothing real. They work on macOS or Linux.

`e2e.sh` is the one that does touch the Mac it runs on: it builds real installer packages, installs them, and removes them again with uninstall and leftovers. It is meant for the throwaway Macs of GitHub Actions and refuses to run elsewhere unless `MACSWEEP_E2E=1` is set.

## License

MIT. Not affiliated with MacPaw or CleanMyMac.

## Releasing

1. Bump `VERSION` in `macsweep` in a PR and merge it.
2. Tag the merge commit and push the tag: `git tag -a v1.2.3 -m "macsweep 1.2.3" && git push origin v1.2.3`.
3. The `release` workflow checks the tag matches `VERSION` and publishes a GitHub Release.
4. Within a day, [homebrew-tap](https://github.com/shannong57/homebrew-tap) opens a tested PR that points the formula at the new release. Start its `bump` workflow from the Actions tab to skip the wait.
