# Powerslide Remake

A project to modernise **Powerslide**, the late-1990s PC off-road racing game, so it runs well on current Windows hardware with modern rendering, resolutions and input.

## Ground rules

- The original game install (`C:\Steam\steamapps\common\Powerslide`) is the reference copy. It stays untouched and is treated as read-only.
- Original game assets are never committed to this repository. Anyone building the project supplies their own legally owned copy of the game.
- Build output stays out of the repository.

## Engine

Built with [Godot 4.7](https://godotengine.org) (MIT licence) in GDScript. Open the folder in Godot, or run it from the command line:

```
godot --path .                                   # track viewer
godot --path . -- --track=alpine --car=mustang --skin=pablo   # pick track, car and paint job
godot --headless --path . --script res://tests/smoke_test.gd   # parse every track
```

The game install is found automatically in the usual Steam folders. Otherwise pass `-- --powerslide-dir=<folder>` or set `POWERSLIDE_DIR`.

## Layout

- `scripts/formats/` readers for the original file formats: `.pf` archives, `.de2` meshes, `.tex` textures, `.str` settings
- `scripts/track/` builds a Godot mesh for a track, reads the start grid, plus the viewer
- `scripts/car/` builds a car (body, four wheels, driver paint job)
- `scripts/core/` finds the game install, opens its archives and settings, converts coordinates
- `tests/` headless checks against the real install

## Status

- `.pf` archive reader, `.de2` mesh reader and `.tex` texture decoder work for all 13 track meshes in `data.pf`.
- All 12 cars build with their wheels and every driver paint job.
- Viewer: pick a track and see the full 12-car starting grid from the original start positions, then fly around. The pole car and its paint job are picked in the UI; the rest of the grid uses the game's drivers.

## Credits

The file format readers are ported from [powerslideremake](https://github.com/dm999/powerslideremake) by Dmitry Polubotko, MIT licence, (c) 2024. Powerslide is (c) Ratbag Games / GT Interactive; this project contains none of its assets.
