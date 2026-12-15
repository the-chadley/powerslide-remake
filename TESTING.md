# Powerslide Remake: tester guide

Thanks for helping test. This is a fan remake of Ratbag's Powerslide (1998), mainly here to try network races.

## What you need

- **Your own copy of Powerslide**, installed. It's on Steam and GOG. The remake comes with none of the original game's tracks, cars, sounds, music or videos. It reads them from your copy each time it runs and never changes or copies it.
- A 64-bit PC. Windows 10 or 11 is tested. The Linux and Mac builds haven't been tried yet, so please report how they go.
- A graphics card with Vulkan support. Almost any card from the last ten years has it.

## Install

1. Download the zip for your system from the [latest release](https://github.com/the-chadley/powerslide-remake/releases/latest) and unzip all of it anywhere. Keep the folders together: `hd_cars` and `hd_textures` hold the new cars and textures.
2. Run `PowerslideRemake.exe` (Windows) or `PowerslideRemake.x86_64` (Linux).
3. The remake looks for Powerslide on Steam and GOG by itself. If it can't find it, click **Find my Powerslide folder** and pick where Powerslide is installed. On Steam that's usually `...\steamapps\common\Powerslide`. Picking the folder above or below it works too. It only asks once.

Windows may warn you about an unknown publisher. Click **More info**, then **Run anyway**.

**Linux:** install Powerslide through Steam (Proton) as usual. The remake reads Steam's Linux library folders.

**Mac:** Steam won't install Powerslide on a Mac. Copy the whole `Powerslide` folder over from a Windows PC, then browse to it. The app isn't signed by Apple, so the first time you open it, right-click it and choose **Open**.

**Older or low-power PCs:** turn on Options > Display > **Frame rate counter**. If it's under 60, the biggest savings are **Effects** Off or Low, **Cars** Classic, **Track detail** Original, **Lighting** Low and **Anti-aliasing** Off. **Render scale** helps when the window is large and the graphics card is the limit. On a 2016 laptop (Radeon R5 M445) that combination runs at a steady 60.

## Playing together

Everyone in a game needs **the same remake version**. You can see it at the bottom right of the title screen. The host turns away anyone running a different build.

Choose **Multiplayer** on the main menu.

### Hosting

1. Choose **Host a game**. The first time, Windows asks whether to let the remake through the firewall. Allow it, at least on private networks.
2. In the lobby, pick your car and driver. As the host you also pick the mode (Race or Fox and Hounds), the track, the laps or fox time, and how many AI cars to add.
3. Tell the others your address (see below). When everyone shows in the player list, choose **Start**.

### Joining

- **On the same network (LAN):** the host's game shows up under **LAN games**. Pick it.
- **Over the internet:** choose **Join by address** and type the host's address.

### Getting connected over the internet

Home routers block incoming connections, so there are two ways to do this:

1. **Tailscale (easiest).** Everyone installs [Tailscale](https://tailscale.com) (free for small groups) and joins the host's tailnet, or the host shares their machine with you. Then join using the host's Tailscale address, which looks like `100.x.y.z`. There's no router setup.
2. **Port forwarding.** The host forwards **UDP port 27410** on their router to their PC and gives everyone their public IP address. LAN discovery uses UDP 27411, but that's only needed on a local network.

### Good to know

- Up to 12 cars in a game: players plus AI.
- The host's PC drives the AI cars and decides the catches in Fox and Hounds.
- Pausing doesn't stop a network race. The others keep driving.
- If someone hasn't finished loading after 30 seconds, the race starts without them.

## Videos (optional)

The original's intro and award videos play only if FFmpeg is installed. On Windows, run `winget install Gyan.FFmpeg`. The remake converts the videos once into its own settings folder. Without FFmpeg, it skips them.

## Reporting problems

Please note your system, the remake version, what you were doing and what went wrong. The remake's log files help a lot:

- Windows: `%APPDATA%\Godot\app_userdata\Powerslide Remake\logs`
- Linux: `~/.local/share/godot/app_userdata/Powerslide Remake/logs`
- Mac: `~/Library/Application Support/Godot/app_userdata/Powerslide Remake/logs`

## Controls

Keyboard or an Xbox-style controller. You can change them in **Options > Controls**. In a race, Esc or Start pauses.
