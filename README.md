<div align="center">
  <img src="Art/Current.png" alt="" width="100">
  <h1>Current for Mac</h1>
  <p><strong>See what’s running on your Mac and what it’s using, all in one place.</strong></p>
  <p>macOS 26+ &nbsp; · &nbsp; Native SwiftUI &nbsp; · &nbsp; No third-party dependencies &nbsp; · &nbsp; <a href="LICENSE">MIT</a></p>
  <p><a href="https://haroone.com/apps/current">Website</a> &nbsp; · &nbsp; <a href="https://github.com/haroonsulahri/current-macos/releases/tag/v2.3.0">Release 2.3.0</a> &nbsp; · &nbsp; <a href="#installation">Installation</a> &nbsp; · &nbsp; <a href="#tour">Tour</a> &nbsp; · &nbsp; <a href="SECURITY.md">Privacy &amp; safety</a> &nbsp; · &nbsp; <a href="ROADMAP.md">Roadmap</a> &nbsp; · &nbsp; <a href="CONTRIBUTING.md">Contribute</a></p>
</div>

**[Watch the 30-second tour](https://haroone.com/apps/current)** · [Download the captioned MP4](https://github.com/haroonsulahri/current-macos/raw/refs/heads/main/Art/Current-Demo.mp4?download=1) · Illustrated with sample data

![All tasks in Current, showing CPU, memory, network activity and battery alongside sample apps including Safari, Photos and Mail](Art/Overview.png)

Current is a free, open-source system monitor for Mac. Check **CPU, memory, network activity, battery and temperature** from one app. Get a quick overview in the menu bar, then open Current to see which apps and background tasks are using the most resources.

Look back at recent activity or turn on alerts for sustained heavy use, low battery and heat. Your history stays on your Mac.

## Installation

**[Download Current 2.3.0 Setup ZIP](https://github.com/haroonsulahri/current-macos/releases/download/v2.3.0/Current-2.3.0-Setup.zip)**

Requires macOS 26 or later and Apple Command Line Tools with the macOS 26 SDK or newer. Tested on Apple silicon. This kit builds the app locally. It includes the release source needed for the build and a [setup script](https://github.com/haroonsulahri/current-macos/blob/main/install.sh). No Homebrew, GitHub account or sudo required.

1. Unzip **Current-2.3.0-Setup.zip** in Downloads. Keep the folder named `Current-2.3.0`.
2. Open Terminal with Spotlight. Paste the line below and press Return.
3. When setup finishes, open **Current** from Spotlight or `~/Applications`.

```sh
/bin/zsh -f ~/Downloads/Current-2.3.0/install.sh
```

**Missing developer tools?** Run `xcode-select --install`, finish Apple’s installer and repeat step 2. If you saved the folder elsewhere, type `/bin/zsh -f ` with a trailing space, drag `install.sh` into Terminal and press Return.

**Already installed?** Setup never replaces an existing copy. Quit Current, compress the installed app in Finder for a backup, then move the old app to Trash before upgrading. To uninstall, quit Current and move the app to the Trash. Use Clear History first to remove stored measurements.

[SHA-256 checksum](https://github.com/haroonsulahri/current-macos/releases/download/v2.3.0/Current-2.3.0-Setup.zip.sha256) · [Full source](https://github.com/haroonsulahri/current-macos/tree/v2.3.0)

### Manual build

To build without the setup script, use a checkout of this branch and run `./build.sh`. Move `dist/Current.app.zip` to your Applications folder and expand it there after removing any previous installation. Automatic updates only apply to future releases with verified binary packages. See [packaging](Packaging/README.md) for details.

Keep build and backup copies zipped. Extracting an extra `.app` in another folder can create a second Spotlight result.

## New in 2.3.0 · Battery estimates

[![Full-charge runtime, cycle trend and charging times with sample data](Art/BatteryTrends.png)](Art/BatteryTrends.png)

Open **Battery health** to see the expected awake time from a full charge. The forecast averages up to five recent measured cycles. Before the first one, it extrapolates only after 20% used and 30 monitored minutes. The separate remaining-time estimate comes from macOS.

- **Runtime averages** use the last 5, 10 and 30 complete cycles. Each cycle adds up to 100% used across unplugged sessions. The trend compares the latest five with the preceding five. Different workloads can change runtime independently of battery health.
- **Light, normal and heavy use** estimate full runtime from the 80th, 50th and 20th percentiles of the duration of uninterrupted 10% drops, multiplied by ten. Current needs at least ten such observations. These describe your own usage patterns.
- **Charging averages** require continuous observation of 20–80% or 0–100%. Missing readings, sleep, charging holds or gaps over 30 seconds can interrupt a measurement. A full-range average may stay empty. There is no need to intentionally discharge your Mac.

Upgrading preserves the last measured cycle from 2.2.0. Clear History resets these estimates.

## Monitoring tools

| Smart insights | Internet usage |
| --- | --- |
| [![Resource advice with sample readings](Art/Diagnostics.png)](Art/Diagnostics.png) | [![Daily transfer totals with sample data](Art/Traffic.png)](Art/Traffic.png) |

- **Smart insights** highlights app memory use, busy transfers, recent CPU spikes and low disk space. Select a finding to investigate it.
- **Mac Storage Overview** opens from the dashboard storage bar or Storage analyzer. Select **Scan Mac** to measure common folders on your startup disk. Expand a category to find the five largest subfolders per location, including individual Lima machines and project folders. **Review** offers suggestions for caches, developer tools, backups and installers in Downloads last modified at least 30 days ago. Current only reveals items in Finder.
- **Check duplicates** optionally compares same-size local files of at least 1 MB across Downloads, Desktop, Documents and Projects. Matches require equal bytes. Compare both paths before making any changes. Identical files can serve different purposes.
- **Folder analyzer** scans Home, Downloads, Applications or a folder you choose. Overview groups scanned files by extension and counts app contents under Apps. Select a category to see up to 30 of its largest files. Review highlights nonempty archives, installers, disk images and large files (500 MB or more directly in Downloads) last modified at least 30 days ago. These are suggestions to check in Finder. Current never deletes files. Scans use logical sizes, skip links and stop at 200,000 entries or 10,000 top-level items. Shared and cloud files can differ from actual disk usage.
- **Internet usage** estimates downloads and uploads by app for today, this week and this month. Tracking is off by default. Totals cover observed external transfers while Current runs, can include LAN and VPN traffic, and pause when localhost is included. Short connections and sleep can leave gaps.
- **Startup manager** reads a snapshot of login and background registrations on request. Toggle Current directly or open macOS Login Items to review and change other apps.
- **Preferences** lets you choose CPU, memory, CPU temperature, free storage, battery and transfer speeds for the menu bar. Turn them all off for the icon alone.

## Tour

| Start with a question | Where to look |
| --- | --- |
| What’s slowing down my Mac? | Open **All tasks** and sort by CPU or memory to see what’s using the most right now. |
| Which apps are sending or receiving data? | Open **Network activity** and compare download and upload rates. |
| What’s using my disk? | Scan Mac estimates allocated sizes. Gray covers unmeasured space including system data and snapshots. Shared blocks can be counted twice. Partial results indicate scan limits or inaccessible items. |
| How much storage is left? | The dashboard and menu bar show used, available and total startup disk space. Available space excludes storage macOS may reclaim later. |
| Why does one app have so many processes? | **App groups** combines helpers and shows their individual contributions. Shared memory can appear in more than one process. |
| When did the spike begin? | **History** keeps 24 hours of minute averages and peaks. **Task history** keeps up to five minutes in memory. |
| How long will this charge last? | **Battery health** shows estimated empty or full time when macOS supplies one, plus session and cycle averages. |
| Is heat slowing my Mac? | **Heat** shows macOS thermal pressure. Optional sensors vary by model. **Alerts** can flag heat, low charge and sustained load. |

**For developers** · Use [Local servers](Art/Dashboard.png) to find a process by port, project, name or PID. Open it to check the folder and parent process.

| App groups | Recent activity |
| --- | --- |
| [![Project and helper totals](Art/Groups.png)](Art/Groups.png) | [![CPU trend](Art/History.png)](Art/History.png) |
| **Battery health** | **Thermal pressure** |
| [![Battery usage and cycle progress](Art/Battery.png)](Art/Battery.png) | [![Temperatures and fans](Art/Heat.png)](Art/Heat.png) |
| **Task inspector** | **Menu bar** |
| [![Sample Vite process and controls](Art/Inspector.png)](Art/Inspector.png) | [![Menu bar overview](Art/MenuBar.png)](Art/MenuBar.png) |

All examples use synthetic data. Run `./preview.sh` in a logged-in desktop session to render the SwiftUI screenshots.

## Reading the numbers

- A task can exceed 100% CPU by using several cores. The dashboard normalizes CPU across the Mac. Network rates depend on available counters. A dash means a reading is unavailable.
- Per-task power estimates cover CPU activity. The battery measures net power across the whole Mac, including the display. A cycle summarizes 100 percentage points of monitored discharge across partial charges, independently of the hardware cycle count. Long gaps and sleep are excluded. Hourly drain needs ten minutes and a two-point drop. Average watts require 80% coverage.
- CPU and GPU sensor labels are limited to the tested M5 Pro. The read-only AppleSMC integration uses undocumented interfaces that can change. [Community sensor research](https://github.com/sebhildebrandt/macos-smc/blob/main/docs/smc-keys.md) helped identify keys. Prefer macOS thermal pressure for overall status.

## Stay in control

**Preferences** manages launch at login, adaptive sampling, the menu bar and optional signed updates. History stays on your Mac. Clearing History also removes battery summaries and saved alerts. Update checks contact GitHub only when requested or enabled.

Inspect a task before changing it. Lowering priority affects scheduling. Pausing can hold open files or connections. Stopping can lose unsaved work. Current restricts system tasks and checks ownership and process identity. A Lima VM shutdown affects every service inside it. Only use it with a trusted local Lima installation.

## Help improve Current

Start with the [contribution guide](CONTRIBUTING.md) and [test plan](TESTING.md). Reports from additional Mac models are especially useful. Remove account names, paths and project details before sharing screenshots. Follow [SECURITY.md](SECURITY.md) for sensitive reports.

[Release notes](CHANGELOG.md) · [MIT license](LICENSE)
