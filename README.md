# ⛳ Golf Menu Bar

A tiny 2D golf game that lives right in your macOS menu bar. Hold the mouse to set the power, release to swing and get the ball into the hole.

![Preview](docs/preview.png)

Written in Swift + AppKit in a single file, with no dependencies. The app is hidden from the Dock and only shows up in the menu bar.

## How to play

- **Hold the left mouse button** on the game: the power bar sweeps back and forth (green → yellow → red) and the club pulls back.
- **Release**: the club hits the ball, which rolls and gradually slows down towards the hole.
- If the ball **rolls over the hole slowly enough**, it drops in; too fast and it rolls past. The club then turns around automatically so you can hit it back.
- Hitting it off the edge: **+1 stroke**, and the ball returns to where it was.
- After holing out, a new hole is created at a random position.
- **Right-click** (or Ctrl+click): view stats, change mode or language, play a new hole, quit the game.

The game is available in **English** and **Tiếng Việt**. It starts in your system language and you can switch under **Language** in the right-click menu; the choice is remembered.

### Par and stats

Every hole has a **par** (the expected number of strokes), shown when the hole starts and in the menu. Par equals the number of full-power rolls needed to reach the hole plus 1 final putt, plus 1 more if there is an obstacle: Classic is par 2, Advanced par 3, Long trail par 3–5.

After holing out, the game shows your result against par: **Eagle** (−2), **Birdie** (−1), **Par**, **Bogey** (+1), **Double bogey** (+2)…

Each mode has its own stats, saved when you quit: holes played, average strokes, total score vs par, best result and number of holes in one. To start over, choose **Reset stats** in the menu.

## Game modes

Change the mode from the right-click menu. The game remembers your choice for next time.

| Mode | Description |
| --- | --- |
| **Classic** | The course fits the menu bar slot; a hole in one is possible. |
| **Long trail** | The course is 2–4 times longer and takes several strokes. The camera follows the ball, and the top corner shows `◀ 120m` to point at the hole and its distance. |
| **Advanced** | Each hole has exactly one random obstacle:<br>🪨 **Rock**: a slow ball bounces back off it, a fast enough one hops over. A lofted shot must fly higher than the top of the rock, or it hits the rock.<br>⛰️ **Slope**: the ball slows going uphill and rolls back if it lacks power; past the top it speeds up downhill. |

![Modes](docs/modes.png)

### Lofted shots

In every mode there is a small button on the right side of the game to choose the shot type: **straight line = roll**, **curve = loft**. Click it to switch.

When lofting:

1. **Hold the mouse** on the course to set the power as usual.
2. While holding, **drag up/down** to raise or lower the launch angle (15°–75°). The angle is shown next to the power bar, with dots showing the ball's rising path.
3. **Release** to hit.

| Angle | Result (100% power) |
| --- | --- |
| Low (~20°) | Flies low, bounces lightly on landing and rolls far. Hard to control (~300pt). |
| 45° | Flies the farthest, bounces twice and rolls a little further (~385pt). |
| High (~70°) | Flies high, bounces a few times and stops near where it lands. Most accurate (~240pt). |

Each time it lands, the ball loses some horizontal speed (`landingGrip`) and bounces lower (`landingBounce`), until it is weak enough to roll on.

For comparison: a full-power roll travels about 240pt.

![Lofted shot](docs/loft.png)

## Installation

Requirements: macOS 12 or later and the Xcode Command Line Tools (`xcode-select --install`).

### Homebrew

```bash
brew install jarzt-pham/tap/menu-golf
open $(brew --prefix menu-golf)/MenuGolf.app
```

Update with `brew upgrade menu-golf`, remove with `brew uninstall menu-golf`.

### From source

```bash
git clone https://github.com/jarzt-pham/golf-menu-bar.git
cd golf-menu-bar
./build.sh
open MenuGolf.app
```

To keep it around, copy it to Applications:

```bash
cp -R MenuGolf.app /Applications/
open /Applications/MenuGolf.app
```

To launch the game at login: **System Settings → General → Login Items → +** and pick `MenuGolf.app`.

### Can't see the game in the menu bar?

- If you use a menu bar manager (Ice, Bartender, Hidden Bar…), it may hide new icons. Drag **MenuGolf** into the visible area.
- On MacBooks with a notch, a crowded menu bar can also make macOS hide some icons.

## Uninstall

Right-click the game → **Quit**, then delete `MenuGolf.app`.

## Tuning the difficulty

The parameters sit at the top of the `GolfView` class in [`main.swift`](main.swift): `friction`, `maxSpeed` (top speed), `captureSpeed` (highest speed at which the ball still drops in), `powerCycle` (power bar speed), `slopeGravity` (slope difficulty), `hopSpeed` (speed needed to hop over a rock), `landingGrip` / `landingBounce` (how much a lofted ball still rolls/bounces after landing). After editing, run `./build.sh` again.
