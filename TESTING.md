# Verifying Current

## Reproduce the checks

```sh
./test.sh
./build.sh
mkdir -p dist
swiftc -O -D TESTING Sources/*.swift Tools/Benchmark.swift -o dist/bench
/usr/bin/time -l dist/bench 160
/usr/bin/time -l dist/bench 22 3
swiftc -O -D TESTING Sources/*.swift Tools/Endurance.swift -o dist/endurance
dist/endurance
```

The first benchmark samples as quickly as possible. The second spaces samples three seconds apart. They exercise collection and in-memory history, excluding the dashboard, disk history, alert notifications and normal idle intervals. CPU time includes the command’s child processes. A change in workload or service count can change the result.

## First release

The integration suite creates disposable child processes for control tests. It also covers battery estimates and cycle boundaries, sensor filtering, history recovery, alert cooldowns, project grouping and signed update validation. The release harness installs into a temporary folder. See [Packaging](Packaging/README.md).

The endurance harness replays 34,560 samples with 1,000 synthetic tasks across 48 simulated hours. In two runs on an M5 Pro, sampled process footprints ranged from 12–27 MiB and 8–9 MiB. The harness checks retained samples and history limits. Memory allocation varies between runs. Measure the full desktop app and battery life separately.

## Remaining release gates

Before distributing prebuilt apps, verify Developer ID signing and notarization, test login after a real logout or restart, run a multi-day GUI soak and a controlled battery comparison, and validate on additional Mac models and supported macOS versions. Test unsupported sensor states without assigning unsupported temperature labels. See the [release guide](Packaging/README.md).
