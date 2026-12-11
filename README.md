# Powerslide Remake

A modern remake of **Powerslide**, the 1998 off-road racing game. Same tracks, cars and handling, with new graphics. It runs on Windows, with untested Linux and Mac builds.

You need your own copy of Powerslide ([Steam](https://store.steampowered.com/search/?term=powerslide) or GOG). The remake reads its tracks, sounds and the rest from there.

## Original and remake

The same spots in the 1998 game and in the remake.

| 1998 | Remake |
|---|---|
| ![Desert, 1998](docs/screenshots/desert-original.jpg) | ![Desert, remake](docs/screenshots/desert-remake.jpg) |
| ![Speedway, 1998](docs/screenshots/speedway-original.jpg) | ![Speedway, remake](docs/screenshots/speedway-remake.jpg) |
| ![Dam, 1998](docs/screenshots/dam-original.jpg) | ![Dam, remake](docs/screenshots/dam-remake.jpg) |

The 1998 pictures are from [IGN's Powerslide video](https://www.youtube.com/watch?v=_HaVa1Se2Yk).

## What's new

- Rebuilt cars and sharper track textures
- New ground, skies, lighting, dust, snow and tyre tracks
- A cockpit for every car, with working gauges and a rear-view mirror
- A modern HUD, widescreen, and keyboard or controller
- Online races for up to 12 players
- Any of the new graphics can be turned off in Options

| | |
|---|---|
| ![Orc cockpit](docs/screenshots/cockpit-orc.jpg) | ![Pickup cockpit](docs/screenshots/cockpit-pickup.jpg) |
| ![Mustang cockpit](docs/screenshots/cockpit-mustang.jpg) | ![Exotic cockpit](docs/screenshots/cockpit-exotic.jpg) |

## Play it

Testers get the full game, with all the new graphics. There are two ways:

- **Download a build** from the [Releases page](https://github.com/the-chadley/powerslide-remake/releases) and follow [TESTING.md](TESTING.md). Version 0.1.0 is older and doesn't have the new graphics.
- **Run the newest version:** install [Godot 4.7](https://godotengine.org), download this repository and open the folder in Godot. It's a big download (about 330 MB).

More: [plans](ROADMAP.md) and [development notes](docs/DEVELOPMENT.md).

## Credits

- Physics, AI and file readers come from [powerslideremake](https://github.com/dm999/powerslideremake) by Dmitry Polubotko (MIT licence, (c) 2024).
- Ground materials and skies are CC0, from [Poly Haven](https://polyhaven.com).
- Cockpit pictures and the [car design sheets](docs/car-sheets/README.md) were made with Google Gemini.
- Powerslide is (c) Ratbag Games / GT Interactive. The HD cars and sharpened textures here are made from its art. The game's own files aren't included.

The remake's code is under the MIT licence (see [LICENSE](LICENSE)).
