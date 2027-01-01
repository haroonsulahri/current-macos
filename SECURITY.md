# Security and privacy

Current runs as the logged-in account. It reads system counters and invokes macOS tools with argument arrays. It uses process names, working directories and open file metadata to identify development services. The app does not save a process log or read network payloads.

The inspector can expose local paths, project names and port numbers. Remove these before sharing a screenshot. Watchlist entries may contain program paths or project labels. Remove them under Preferences.

## History and notification privacy

Current stores aggregate readings and generic alert descriptions in `~/Library/Application Support/Current/history.json`. The running app prunes chart points and alerts older than 24 hours. Battery summaries can persist longer. Current keeps up to 30 completed cycle durations, 30 charging times per range, 60 discharge intervals and the counters needed to continue a measurement. Data stays on disk while the app is closed. Use the trash button in History to clear it. No task names or file paths are written to this history. Optional local notifications can appear on your lock screen according to macOS settings. Notification Center manages its own copies.

Internet usage tracking is optional and off by default. When enabled, Current saves daily app or process names and transfer totals in a separate `history.json.traffic` file beside the aggregate history. It retains up to 31 calendar days while running. It combines matching names and groups additional names after 256 per day under Other processes. It does not store destinations or browsing history. Turning tracking off pauses collection. Clear totals or Clear History removes the saved totals.

Storage scans run on demand and keep results in memory. The default scan reads metadata. Selecting **Check duplicates** also reads local file contents in Downloads, Desktop, Documents and Projects. Comparison uses 128 KiB chunks and stops at 4 GB of reads, 5,000 comparisons or 100 matches, with at most 20,000 candidate paths. The overview skips symbolic links, other volumes and dataless entries, and limits traversal to 64 levels and 100,000 entries per location (500,000 for projects, apps and user caches). Current never uploads, moves or deletes scanned files. macOS may request folder access. Denying access leaves the results partial. Startup manager reads a local macOS registration snapshot on request and keeps it in memory. Registration does not establish that a process is running. Use System Settings to confirm the current status.

## Process controls

Current checks ownership and the recorded process start time before acting. It blocks controls for itself, other users and selected infrastructure. These checks reduce mistakes. They cannot identify every critical process or eliminate every race between checking and sending a signal.

A Lima shutdown uses a local limactl installation. Only use it with a trusted installation. No elevated helper is installed.

## Recovery and updates

Current keeps one previous aggregate history snapshot alongside the primary history. Clearing History removes the fallback as well. A bundled, unprivileged helper for each paused task watches a pipe from Current and checks the owner, PID, start time and stopped state before resuming a task after an unexpected exit.

Automatic updates are opt-in. Checking releases contacts GitHub over HTTPS without a GitHub account. No monitoring samples are included. The public key for verifying release archives is bundled with the app. Local development packages use detached signatures. See [Packaging](Packaging/README.md) for the Apple signing workflow.

## Reporting

Use the repository’s private vulnerability reporting option if available. Otherwise ask the maintainer for a private contact channel without posting sensitive details. Include the version, macOS release, expected behavior and a minimal example using disposable test processes.
