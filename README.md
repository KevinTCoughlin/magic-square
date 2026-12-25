# Magic Square

[![CI](https://github.com/KevinTCoughlin/magic-square/actions/workflows/ci.yml/badge.svg)](https://github.com/KevinTCoughlin/magic-square/actions/workflows/ci.yml)
[![Sponsor](https://img.shields.io/badge/sponsor-KevinTCoughlin-ff69b4)](https://github.com/sponsors/KevinTCoughlin)

A 3x3 math puzzle game where all rows, columns, and diagonals must sum to the target number.

## Requirements

- [Godot 4.8+](https://godotengine.org/)
- [mise](https://mise.jdx.dev/) (optional, for dev tooling)
- [just](https://github.com/casey/just) (optional, task runner)

## Quick Start

```bash
# Run the game
godot --path .

# Or with just
just run
```

## Development Setup

```bash
# Install dev dependencies (mise + just required)
just setup

# Run checks (format + lint)
just check

# Run tests
just test

# Watch for changes
just watch
```

The required GitHub Actions workflow stays on Godot 4.8-stable. A separate
manual Linux trial (`.github/workflows/godot-4.9-trial.yml`) can be started
from the Actions tab to import, test, and check translations on Godot 4.9-dev1.

## Features

- **3x3 Magic Square** - Fill cells so all rows, columns, and diagonals equal N
- **Difficulty Levels** - Easy (2-3 hidden), Medium (4-5), Hard (6-7 hidden cells)
- **Seeded Puzzles** - Enter a seed for reproducible puzzles
- **Real-time Feedback** - Sum indicators show progress with color coding
- **Hints** - The Hint button fills one empty cell with a number that keeps the puzzle solvable, or corrects a wrong entry first. Hints never give a wrong number, and repeated hints finish the puzzle. A puzzle solved with hints counts as completed but sets no best time
- **Best Times** - Solving a puzzle shows your time and your best for that difficulty, with "New best!" when you beat it (times show as mm:ss, or h:mm:ss past an hour). The Stats button shows each difficulty's best time, puzzles solved and how many used hints, plus the total solved
- **Undo/Redo** - Undo and Redo buttons under the grid (or Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z) step back and forward through your edits, one cell entry at a time, including hints. An undone hint still counts as used. A solved puzzle stays solved, and a new or resumed puzzle starts with no history
- **Save/Resume** - Game state persists between sessions, including the clock: it is also saved when the game loses focus or goes to the background
- **Localization** - English and German translations (TranslationServer)
- **Accessibility** - Screen reader support (AccessKit), keyboard navigation, high contrast theme

## Controls

| Key | Action |
|-----|--------|
| Arrow Keys | Move to the next editable cell (stops at the grid edge) |
| Numbers | Enter values |
| Tab | Cycle focus |
| Hint button | Fill or correct one cell (focus moves to it) |
| Ctrl+Z / Undo button | Undo the last cell entry (focus moves to it) |
| Ctrl+Y, Ctrl+Shift+Z / Redo button | Redo it (in the seed field these keys edit the seed instead) |
| Stats button | Show or hide best times and solve counts |
| Esc | Quit |

## Project Structure

```
.
├── game.gd                  # Main game controller
├── game.tscn                # Game scene/UI
├── cell.gd                  # Grid cell logic
├── cell.tscn                # Cell scene
├── puzzle_generator.gd      # Magic square generation
├── undo_history.gd          # Undo/redo of cell edits
├── globals/game_state.gd    # State persistence (autoload)
├── resources/               # Custom resources
├── translations/            # i18n CSV files
├── themes/                  # UI themes (default, high contrast)
├── tests/                   # GUT unit tests
├── .devcontainer/           # GitHub Codespaces config
└── Justfile                 # Task runner commands
```

## Available Commands

```bash
just              # List all commands
just run          # Run game
just edit         # Open in Godot editor
just test         # Run GUT tests
just fmt          # Format GDScript
just lint         # Lint GDScript
just check        # Run all checks
just clean        # Remove generated files
just seed         # Generate random seed
```

## Platform Support

- macOS (Apple Silicon, Intel)
- Windows x64
- Windows ARM64 (Snapdragon)
- Linux x64

Renderer fallback chain: D3D12 → Vulkan → OpenGL (for Intel Arc / integrated GPUs).

## License

MIT
