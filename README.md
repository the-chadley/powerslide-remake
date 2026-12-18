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

### Videos

The same race in both, side by side: the 1998 game on the left and the remake on the right, on the same track, car and camera. Click one to watch it on YouTube, or watch them all in the [playlist](https://www.youtube.com/playlist?list=PLVmW3r4z9j2A).

| | |
|---|---|
| [![Sandblaster, Warthog](https://img.youtube.com/vi/SYXWOCFOftI/hqdefault.jpg)](https://www.youtube.com/watch?v=SYXWOCFOftI)<br>Sandblaster, Warthog | [![Speedway, Sabre](https://img.youtube.com/vi/9K4o0nU1mbY/hqdefault.jpg)](https://www.youtube.com/watch?v=9K4o0nU1mbY)<br>Speedway, Sabre |
| [![The Dam, Big Heaver](https://img.youtube.com/vi/aSqzD6B8G7k/hqdefault.jpg)](https://www.youtube.com/watch?v=aSqzD6B8G7k)<br>The Dam, Big Heaver | [![Devil's Elbow, Orc](https://img.youtube.com/vi/5Y7UWXvzTsg/hqdefault.jpg)](https://www.youtube.com/watch?v=5Y7UWXvzTsg)<br>Devil's Elbow, Orc |
| [![Mineshafted, Skeeto](https://img.youtube.com/vi/2E9YdSdPjic/hqdefault.jpg)](https://www.youtube.com/watch?v=2E9YdSdPjic)<br>Mineshafted, Skeeto | [![The Freezer, Pickup](https://img.youtube.com/vi/hJuBYFpR2FE/hqdefault.jpg)](https://www.youtube.com/watch?v=hJuBYFpR2FE)<br>The Freezer, Pickup |
| [![Urban Brawl, Supercar](https://img.youtube.com/vi/ARKi-R7FOZI/hqdefault.jpg)](https://www.youtube.com/watch?v=ARKi-R7FOZI)<br>Urban Brawl, Supercar | [![Nutopia, Sabre](https://img.youtube.com/vi/BKWxCYogKbo/hqdefault.jpg)](https://www.youtube.com/watch?v=BKWxCYogKbo)<br>Nutopia, Sabre |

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

1. Download the zip for your system from [Releases](https://github.com/the-chadley/powerslide-remake/releases/latest) and unzip it.
2. Run `PowerslideRemake.exe`.
3. If it can't find Powerslide by itself, click **Find my Powerslide folder** and pick where it's installed.

That's it. [TESTING.md](TESTING.md) covers Linux, Mac and playing online.

To run the newest code instead, open this folder in [Godot 4.7](https://godotengine.org).

More: [plans](ROADMAP.md) and [development notes](docs/DEVELOPMENT.md).

## Credits

- Physics, AI and file readers come from [powerslideremake](https://github.com/dm999/powerslideremake) by Dmitry Polubotko (MIT licence, (c) 2024).
- Ground materials and skies are CC0, from [Poly Haven](https://polyhaven.com).
- Cockpit pictures and the [car design sheets](docs/car-sheets/README.md) were made with Google Gemini.
- Powerslide is (c) Ratbag Games / GT Interactive. The HD cars and sharpened textures here are made from its art. The game's own files aren't included.

The remake's code is under the MIT licence (see [LICENSE](LICENSE)).
