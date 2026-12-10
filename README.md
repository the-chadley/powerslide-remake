# Powerslide Remake

A project to modernise **Powerslide**, the late-1990s PC off-road racing game, with modern rendering, resolutions and input, and to bring it to more platforms than the original's Windows: Windows, Linux and macOS builds today, with Android, iPhone and a web version as possible later targets. It plays from your own copy of the original game.

**Testers:** download a build from the Releases page and read [TESTING.md](TESTING.md). **Plans:** see [ROADMAP.md](ROADMAP.md).

| | |
|---|---|
| ![Racing on the desert track](docs/screenshots/race-desert.jpg) | ![Racing on the alpine track](docs/screenshots/race-alpine.jpg) |
| ![Choosing a track, with lap records](docs/screenshots/menu-track.jpg) | ![Choosing a car](docs/screenshots/menu-car.jpg) |

*Screenshots of the remake running on the original game's art. The art is read from the player's own copy and is not part of this repository.*

## Ground rules

- The original game install (for example `C:\Steam\steamapps\common\Powerslide`) is the reference copy. It stays untouched and is treated as read-only.
- Original game assets are never committed to this repository. Anyone building the project supplies their own legally owned copy of the game.
- Build output stays out of the repository.

## Engine

Built with [Godot 4.7](https://godotengine.org) (MIT licence) in GDScript. Open the folder in Godot, or run it from the command line:

```
godot --path .                                   # the game: title screen and menus
godot --path . -- --track=alpine --car=mustang --skin=pablo   # straight into a race (skips the menus)
godot --headless --path . --script res://tests/smoke_test.gd   # parse every track
godot --headless --path . --script res://tests/physics_test.gd # drive on every track
godot --headless --path . --script res://tests/ai_test.gd      # AI race on every race track
godot --headless --path . --script res://tests/race_test.gd    # full races: laps, positions, results
godot --headless --path . --script res://tests/menu_test.gd    # menus: every card's art, every driver's car
godot --headless --path . --script res://tests/input_test.gd   # simulated controller in the menus and the pause menu
godot --headless --path . --script res://tests/options_test.gd # settings file, Options screen, rebinding
godot --headless --path . --script res://tests/save_test.gd    # lap records and personal bests
godot --headless --path . --script res://tests/champ_test.gd   # championship points, awards, menus
godot --headless --path . --script res://tests/fox_test.gd     # Fox and Hounds rules, chasing AI, menus
godot --headless --path . --script res://tests/unlocks_test.gd # the optional original unlocks
godot --headless --path . --script res://tests/net_test.gd     # two copies race and play Fox and Hounds over the network
godot --headless --path . --script res://tests/fmv_test.gd     # the original's videos convert and play
godot --headless --path . --script res://tests/lighting_test.gd # each track's sun and sky, read from its baked lighting
godot --headless --path . --script res://tests/effects_test.gd # dust, snow, smoke and skid marks; never touch the physics
```

Menus: left/right (d-pad or stick, which step one card at a time and repeat when held) to choose, Enter (controller A) to pick, Esc (controller B) to go back, and up/down on the track screen to change the laps. In a race, Esc or controller Start pauses everything and opens Resume, Restart race, Options and Quit to main menu; Start, Esc or B resumes. Switching away from the window pauses too. Enter or A on the results board goes back to the menus.

Championship (as the original, ported from dm999's Championship): pick a difficulty, car and driver, then race the first tracks of the original's list in order, 3 on Novice (Sand Blaster, Speedway, the Dam), 5 on Advanced (plus Devil's Elbow and Mineshafted) and 8 on Expert and Insane (plus the Freezer, Urban Brawl and Nutopia), each over its own number of laps. The first six score 10, 7, 5, 3, 2 and 1 points. The championship screen shows each race's result and the standings; Enter / A races the next one, X / Delete twice retires. At the end the original's awards are given: its fruit for winning, winning every race, winning Expert or Insane in each car, coming last every time, and beating Ratbag's hot lap on a track. A championship in progress is saved, so it can be carried on after quitting. Everything is open by default, as the installed game ships. Options > Game > Original unlocks brings back the original's progression: three tracks, four cars and Novice to start, and each championship win opens more (Novice: Devil's Elbow and Mineshafted; Advanced: the Freezer, Urban Brawl, Nutopia, the Stunt track, the Pickup and the Skeeto; Expert: the Luge and the Supercar), with each difficulty opened by a win on the one before.

Fox and Hounds: one car is the fox and the rest chase it; touch the fox and you become it, and the first to spend the set time as the fox wins. Played on the two Fox and Hounds arenas; up/down on the track screen sets the time, 1 to 10 minutes (2 by default; the original's was 4). The original only played this between people over a network, so the remake adds three AI hounds (scripts/ai/chase_driver.gd) that aim where the fox is heading, while an AI fox runs for the part of the arena furthest from them. The manual leaves the details open, so the remake chooses: the first fox is drawn at random, a catch is two cars touching, and a new fox can't be caught for 5 seconds. On screen: who the fox is and how far away, everyone's time as the fox, a radar, and a FOX marker over the car.

Multiplayer (the original had LAN and internet play for up to 12): one player hosts on their own PC and the others join, by address or from the games found on the LAN. Over the internet the simplest way is a virtual LAN such as Tailscale (join by the host's Tailscale address); otherwise the host opens UDP port 27410. Everyone needs their own Powerslide install. In the lobby each player picks a car and driver; the host picks a race or Fox and Hounds, the track, laps or fox time, and how many AI cars (driven on the host's PC) at what difficulty. Each PC drives its own car with the full physics and sends its state 30 times a second; the others show it a tenth of a second behind, blended between updates. Bumps are worked out by each car's own PC. Finish times are shared so every results board agrees, and in Fox and Hounds the host decides the catches. The pause menu doesn't stop a network race. To try it on one PC, run two copies: one with `-- --net-host`, the other with `-- --net-join=127.0.0.1` (scripts/net/net.gd lists the other test flags).

Packaging for testers: `pwsh tools/package.ps1` exports Windows and Linux builds (add `-Mac` for macOS) into `dist/` as zips holding the program and TESTING.md, the testers' guide; it needs Godot's export templates. The build finds each player's own Powerslide (every Steam library, GOG, a `Powerslide` folder beside the program) or asks them to browse to it. Only the same remake version (`application/config/version` in project.godot, shown on the title screen) can join a host.

Videos: the original's FMVs (the Ratbag logo and intro at start-up, the trophy for winning a championship and a clip for each fruit award) are Cinepak AVIs inside gameshell.pf, which Godot can't play. The first time each is needed it is converted to Ogg Theora with FFmpeg into the game's user folder (`%APPDATA%/Godot/app_userdata/Powerslide Remake/fmv`), never into the project. FFmpeg is found on PATH or where winget installs it (`winget install Gyan.FFmpeg`), or set `[video] ffmpeg=<path>` in settings.cfg; without it the videos are skipped. Any key skips a clip, Esc or B skips them all, and Options > Game > Intro videos turns the start-up ones off.

Track detail (Options > Display): High and Medium lay new sand, snow, mud, tarmac and rock over the original track textures, light their bumps by the track's own sun, and give walls and signs relief, and give buildings the grain of concrete, wood, metal, brick or plaster, windows set into their walls and the sky reflected in them (`WALLS` in the same file); High adds depth to the ground, tyre ruts in soft ground, and stones and dry grass. Both also replace the painted skies with photographed ones and add haze towards the horizon. What each texture is made of is in `RULES` (scripts/track/track_detail.gd), and each track's sky in `SKIES` (scripts/track/track_sky.gd). The materials and skies are CC0, from Poly Haven. Sharpened copies of the original textures, if you make them (tools/upscale_textures.py, with Real-ESRGAN), are read from `hd_textures/`; they come from the original's art, so they are never committed.

Records: each track keeps the original's table of the 12 best laps, starting with its own made-up drivers and times from `hiscores.str`. As in the original, a finished race (or time trial) enters your best lap under your name (Options > Game), supercars don't count, and night Speedway shares Speedway's table. The remake also keeps your best lap on each track in each car and your best race time for each number of laps, and shows them on the track and car screens. Saved to `user://save.cfg`, next to the settings.

Options (main menu or pause menu): Game (your name, manual or automatic gears, starting camera, pause on focus loss), Display (windowed, borderless or exclusive fullscreen, window size, V-sync, anti-aliasing, and lighting quality; the game is locked to 60 fps, the physics rate), Sound (master, music and effects volume, music in races, and which of the original's tunes plays), HUD (style and see-through look) and Controls (one key and one controller input per driving action, rebindable, plus the stick dead zone). LB / RB or Page Up / Down switch tabs. Settings are saved to `user://settings.cfg` (on Windows `%APPDATA%/Godot/app_userdata/Powerslide Remake/settings.cfg`); F1, F2, M and the view key change and save them in a race too.

Driving (default keys, all rebindable in Options > Controls): arrow keys steer, accelerate and brake, Space is the handbrake, A/Z change gear (automatic box: Z twice for reverse), R restarts the race, T puts you back on track. V cycles the original's four views (bumper, chase low, chase, chase close). F toggles a free camera (right mouse to look, WASD to move). M turns the music on or off. F1 cycles the HUD: modern, the original dash in every view, or off. F2 switches the modern HUD between see-through (the default) and solid. Tab shows the track and car menu, which hides itself when the lights go green. After the finish, Enter (controller A) brings up the results straight away.

Controller (any XInput/Xbox-layout pad): right trigger accelerates, left trigger brakes, left stick or d-pad steers (analog on the stick), A is the handbrake, X puts you back on track, RB/LB change gear, Y changes view, Back restarts.

```
```

The game install is found automatically in the usual Steam folders. Otherwise pass `-- --powerslide-dir=<folder>` or set `POWERSLIDE_DIR`.

Crash recovery (a modern extra, not in the original): a car that stays upside down for 5 s, barely moves for 6 s while trying to, falls off the world, or (AI only) drives against the racing line for 8 s is put back, stopped, at a spot where it was last driving cleanly, about 1.5 s before the trouble. The original's own self-righting push still gets its chance first. See `scripts/physics/car_recovery.gd`.

## Layout

- `scripts/formats/` readers for the original file formats: `.pf` archives, `.de2` meshes, `.tex` textures, `.str` settings
- `scripts/track/` builds a Godot mesh for a track, reads the start grid, plus the viewer
- `scripts/car/` builds a car (body, four wheels, driver paint job)
- `scripts/race/` the championship (`championship.gd`), laps, positions and the finish: the track's lap line (`laptrack.lpf`), each car's lap counter and times, the running order and the results
- `scripts/core/fmv.gd`, `scripts/menu/fmv_player.gd` the original's videos (converted with FFmpeg, played full screen)
- `scripts/menu/loading_screen.gd` the original's loading screen (layout from dm999's UIBackground); `scripts/menu/prompts.gd` button prompts for the last device used
- `scripts/net/` network play: the Net autoload (hosting, joining, lobby, LAN discovery, race messages) and NetCar (other machines' cars, smoothed)
- `scripts/hud/` the remake's modern HUD (standings with gaps, mini-map, lap times, rev dial), the original dashboard drawn from the game's own artwork, and the results board
- `scripts/audio/` race sound: engines, tyres, crashes, start beeps and the track's music, all read from the install (`scripts/formats/its_sound.gd` reads the game's .its samples)
- `scripts/ai/` the original opponents: per-driver neural networks following each track's racing lines, and the original grid lineups per difficulty
- `scripts/physics/` the original game's physics: track collision and surface types, car tuning, wheels and suspension, engine and gearbox, car-to-car bumps and slipstream
- `scripts/menu/` the front end: title, mode, difficulty, track, car and driver screens drawn with the original menu art from `gameshell.pf` / `patch.pf`, and the settings it hands to the race
- `scripts/core/` finds the game install, opens its archives and settings, converts coordinates, the player's own settings (`game_settings.gd`: settings file, audio buses, driving controls) and records (`save_data.gd`)
- `tests/` headless checks against the real install

## Status

- `.pf` archive reader, `.de2` mesh reader and `.tex` texture decoder work for all 13 track meshes in `data.pf`.
- All 12 cars build with their wheels and every driver paint job.
- Viewer: pick a track and see the full 12-car starting grid from the original start positions. The pole car and its paint job are picked in the UI; the rest of the grid uses the game's drivers.
- Physics: the original car physics at its fixed 60 steps a second, with each car's own tuning, splines and per-surface grip. All 12 cars take about 2 ms per step.
- AI opponents: 11 opponents driven by the original game's AI data (easy, medium, hard or insane), with its grid lineups and Ready / Set / Go start. You start at the back, as in the original. Their lap pace matches the original's default lap-record table. Stunt, Luge and both Fox and Hound tracks are solo tracks, as in the original.
- Races: the track's own number of laps, lap counting with the original's checkpoints, live positions, lap times (best and total), the finish sign and the track's finish camera, then a results board. Cars still racing when you finish get estimated times, as in the original's finish board. After the finish the AI drives your car on (a choice of this remake).
- Dashboard: each driver's own dash strip and rev counter from the game files, with the needle, shift lamps and speed digits, plus position, lap, lap time and gear in the dash font and the relative-position slider with every car's icon. It is used in the bumper view, or everywhere if you pick it with F1.
- Modern HUD (the default in the chase views, a remake addition): position and a standings tower with time gaps, a mini-map of the racing line with every car (not on the special levels), lap and best times, and a compact rev dial. Analog instruments styled per car after its original rev counter (chrome and red splatter for Feral Max, rust for the Mustang, teal swirl for the Exotic, red and green for the Orc, olive for the Skeeto, riveted brass for the Pickup, neon in each driver's colour for the Supercar).
- Menus: the original's flow (title, mode, difficulty, track, car, driver) rebuilt with its own artwork, names, stat bars, track descriptions and driver bios, at any resolution, with keyboard, mouse and controller, and the original menu music. Championship, Single Race, Time Trial, Fox and Hounds, Multiplayer and Options all work. Everything is unlocked unless Original unlocks is on. Delete / X on the track screen shows the track's 12-place lap records. Button prompts follow whatever you last touched: keyboard names, or Xbox controller buttons.
- Loading: the original's loading screen while a race builds (the track's picture, the difficulty badge, the track record and a progress bar; in a championship the season's tracks as slices with this round lit).
- Audio: every car's engine (three pitched loops for yours, one for each opponent, placed in 3D), tyre noise per surface, crash sounds, the Ready / Set / Go beeps, and each track's own music from the install's `music` folder.

## Credits

Ground materials (assets/ground) are packed from CC0 textures by [Poly Haven](https://polyhaven.com). The file format readers, physics and AI are ported from [powerslideremake](https://github.com/dm999/powerslideremake) by Dmitry Polubotko, MIT licence, (c) 2024. Powerslide is (c) Ratbag Games / GT Interactive; this project contains none of its assets.

## License

The remake's code is MIT licensed (see LICENSE), including the parts ported from dm999/powerslideremake under its own MIT license. Powerslide itself is not included and not covered: you need your own copy.
