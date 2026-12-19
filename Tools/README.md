# Survival playtests

From the repository root on a Mac with Xcode and Metal, run `Tools/playtest.sh 20261212 6`. The first argument is the seed and the second is the number of candidates. Both are optional. Change the seed for a new batch. Running again replaces the Markdown report and CSV for that seed in the working directory.

Each shuffled group of six covers VIBEBALL, piston and spinner once with gravity and once without. Targets range from 10 to 59 seconds. Each candidate gets 100 independent single-ball launches in the game's SpriteKit scene at 60 Hz. The runner uses a simulated clock and skips audio, haptics, particles and progress updates. Launches sample valid positions, directions and 1–360 frames of idle motion. With gravity on, launch speed ranges from 30 to 210 points per second. With gravity off, the level's ballSpeed controls motion. No taps or player strategy are modeled.

Treat the ratings as rough comparisons. For example, 50 wins out of 100 gives a sampling uncertainty of roughly ±10 percentage points at 95% confidence. The seed controls the inputs, but physics may vary across OS versions or devices. Review candidates on a phone before copying a factory call into the levels array in Vibeball/SurvivalLevel.swift.

# Infection checks

Run these from the repository root on macOS with Xcode installed.

```sh
swiftc -D SURVIVAL_BENCHMARK Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift Tools/InfectionCheck.swift -o /private/tmp/VibeInfectionCheck
/private/tmp/VibeInfectionCheck
```

The rule checks cover immediate spread, independent expiration, permanent neutrality, and both outcomes. With Metal available, the runner also simulates ten default rounds and six custom rounds per arena at 60 Hz, including maximum density with six safehouses. Two directed launches per arena verify outward doorway clearance and solid back walls. It checks initial ball spacing, settings persistence, round completion, and reset. Win counts vary between runs.

# Color Wars checks

Run from the repository root on macOS with Xcode installed.

```sh
swiftc -D SURVIVAL_BENCHMARK Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift Tools/ColorWarsCheck.swift -o /private/tmp/VibeWarsCheck
/private/tmp/VibeWarsCheck
```

The rule checks cover painting, repainting, breaking, target protection and scoring. With Metal available, a directed shot sequence verifies that a ball can cross through a broken brick and score. Nine simulated rounds cover default, minimum and maximum settings, starting sides, pause, resume, victory and reset.

# Shockwave checks

Run from the repository root on macOS with Xcode installed.

```sh
swiftc -D SURVIVAL_BENCHMARK Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift Tools/ChainCheck.swift -o /private/tmp/VibeChainCheck
/private/tmp/VibeChainCheck
```

Checks cover default settings, the speed range, target counts and full clears. With Metal available, 15 rounds exercise default play, dense arena clears, single-launch rounds, pause, resume, settings persistence and reset.

# Mode releases

Set each switch in `GameCatalog.current` at the top of `Vibeball/GameModel.swift` before building a release. Hidden modes fall back to Sandbox on launch. Earned trophies stay saved while hidden. Assign new trophies to their mode in `Achievement.mode`.

To check all eight combinations of modes, saved selections and trophy visibility, run the following on macOS.

```sh
swiftc -D SURVIVAL_BENCHMARK Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift Tools/CatalogCheck.swift -o /private/tmp/VibeCatalogCheck
/private/tmp/VibeCatalogCheck
```

# Laser checks

Run from the repository root on macOS with Xcode and Metal.

```sh
swiftc -D SURVIVAL_BENCHMARK Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift Tools/LaserCheck.swift -o /private/tmp/VibeLaserCheck
/private/tmp/VibeLaserCheck
```

The runner checks settings persistence, forward and rear clearance, burst timing, and 40 launches in each fixed Laser level. It also tests Sandbox splitting, Soundwave completion, Last Ball Standing elimination, pause and reset.
