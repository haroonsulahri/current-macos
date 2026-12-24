<div align="center">
  <img src="Art/Current.png" alt="" width="100">
  <h1>Current for Mac</h1>
  <p><strong>Find the app, helper or local server keeping your Mac busy.</strong></p>
  <p>macOS 26+ &nbsp; · &nbsp; Native SwiftUI &nbsp; · &nbsp; No third-party dependencies &nbsp; · &nbsp; <a href="LICENSE">MIT</a></p>
  <p><a href="https://haroone.com/apps/current">Website</a> &nbsp; · &nbsp; <a href="https://github.com/haroonsulahri/current-macos/releases/tag/v1.0.0">Release 1.0.0</a> &nbsp; · &nbsp; <a href="#installation">Installation</a> &nbsp; · &nbsp; <a href="#tour">Tour</a> &nbsp; · &nbsp; <a href="SECURITY.md">Privacy &amp; safety</a> &nbsp; · &nbsp; <a href="ROADMAP.md">Roadmap</a> &nbsp; · &nbsp; <a href="CONTRIBUTING.md">Contribute</a></p>
</div>

![Current showing eight sample services, ports and resource use](Art/Dashboard.png)

Current brings CPU, memory, network activity, battery use and temperature into one Mac window. Open the menu bar for a quick check, or follow a spike down to a project, an app and its helper processes.

## Installation

For the first release, build from source on macOS 26 or later. Use Xcode 26 or newer, or compatible Apple Command Line Tools with the macOS 26 SDK. Apple silicon is the tested target. No GitHub account, package manager or administrator access is needed to run the app.

1. Download and extract the [1.0.0 source ZIP](https://github.com/haroonsulahri/current-macos/archive/refs/tags/v1.0.0.zip), or clone this repository.
2. Open Terminal in the extracted folder containing `build.sh`.
3. Build the app and copy it to your personal Applications folder.

```sh
./build.sh
mkdir -p "$HOME/Applications"
if [ -e "$HOME/Applications/Current.app" ]; then
  echo "Current is already installed. See the upgrade instructions below."
else
  ditto dist/Current.app "$HOME/Applications/Current.app" && open "$HOME/Applications/Current.app"
fi
```

For an upgrade, quit Current and move the old app out of Applications before copying. The build script creates a locally signed app for your Mac’s architecture. Version 1.0.0 is a source release. Automatic updates only apply to future releases with verified binary packages. See [packaging](Packaging/README.md) for distribution requirements.

## Tour

| Start with a question | Where to look |
| --- | --- |
| Why does one app have so many processes? | **App groups** combines helpers and shows their individual contributions. Shared memory can appear in more than one process. |
| Who is using port 5173? | **Local servers** searches by port, project, name or PID. Open a task to check its path and parent. |
| When did the spike begin? | **History** keeps 24 hours of minute averages and peaks. **Task history** keeps up to five minutes in memory. |
| How long will this charge last? | **Battery health** shows estimated empty or full time when macOS supplies one, plus session and cycle averages. |
| Is heat slowing my Mac? | **Heat** shows macOS thermal pressure. Optional sensors vary by model. **Alerts** can flag heat, low charge and sustained load. |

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
