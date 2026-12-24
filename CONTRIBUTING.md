# Contributing

Keep the monitor usable without administrator privileges. Changes to process controls should include a test for the refusal path and a test using a child process created by the suite.

## Project map

- Sources/Monitor.swift collects and labels measurements.
- Sources/Actions.swift validates process identity and handles user actions.
- Sources/Current.swift contains the dashboard, inspector and menu bar.
- Sources/Status.swift contains preferences, diagnostics and battery health.
- Sources/BatteryUsage.swift tracks session and cycle summaries.
- Tests/ControlTest.swift runs local integration checks. The control target is a temporary sleep process.
- Art contains the icon generator and a dashboard preview with synthetic data.

## Before opening a pull request

Run the formatter, tests and build from a clean checkout.

```sh
xcrun swift-format format --in-place Sources/*.swift Tests/*.swift Art/*.swift
./test.sh
./build.sh
```

For UI changes, check light and dark appearances, narrow window sizes, sorting, search, the inspector and the menu bar. Run ./preview.sh in a logged-in desktop session to refresh the example. Inspect the image before committing it. Keep personal data out of examples, logs and issues.

## Release checklist

1. Update the bundle versions in build.sh and the changelog.
2. Build and run tests from the source archive on a clean Mac. Confirm that the app opens after closing the dashboard.
3. Review staged files, commit metadata, artwork and license. Exclude dist, local paths and credentials.
4. For a source release, tag the reviewed revision and archive tracked files with git archive. Verify the ZIP and publish its SHA-256 checksum.
5. Follow the [release guide](Packaging/README.md) and [verification checklist](TESTING.md). Keep keys and release credentials outside the repository.
