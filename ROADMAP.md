# Roadmap

The plan for the remake, as of December 2026. Phase 1 restores everything the 1998 game could do. Phase 2 makes it look like a modern game. Phase 3 takes it beyond Windows.

**Where it's at:** Phase 1 is done. Phase 2 is well under way: HD cars, new track detail, lighting, wheel effects and cockpits are in. Version 0.2.0 is the first download with all of it.

## Releases

| Version | What's in it |
|---|---|
| 0.1.0 | The full original game and network races. |
| 0.2.0 | The new look: HD cars, sharper textures, new ground, skies and lighting, dust, snow and smoke, cockpits with a rear-view mirror, and fixes below. Downloads for Windows, Linux and Mac, built automatically when a version is tagged. |

Fixes in 0.2.0: the HUD direction arrow draws cleanly, the loading screen shows as soon as a race starts loading, and the invisible walls (on Devil's Elbow and elsewhere) are no longer drawn.

Every visual change keeps a "Classic" switch, so the original look is never lost. The remake reads the original game's files from the player's own copy. It ships HD cars and sharpened textures made from that art.

## Phase 1: the full original game (done)

| # | Feature | State |
|---|---|---|
| | Tracks, cars, skins | Done. All 13 tracks and 12 cars load from the player's install. |
| | Physics | Done. The original physics at a fixed 60 steps a second, with per-surface grip, slipstream and car bumps. |
| | AI | Done. Up to 11 opponents on the original neural-net AI, four difficulties, the original grids. |
| | Race flow, cameras, HUD, audio | Done. Laps, positions, finish camera, results, bumper and chase views, a modern HUD per car class plus the original dash, engines, crashes and the original music. |
| 1.1 | Options and settings file | Done. Display, sound, HUD and controls, remappable for keyboard and controller. Locked to 60 fps. |
| 1.2 | Save data | Done. The original's 12-place lap records, personal bests and championship progress. |
| 1.3 | Championship | Done. Three to eight rounds by difficulty, the original's points and fruit awards, and the original unlocks as an option. |
| 1.4 | Fox and Hounds | Done. The original was multiplayer only; the remake adds AI hounds for playing alone. |
| 1.5 | Network multiplayer | Done. Up to 12 cars over LAN or the internet: host, join by address, LAN list, lobby. See below. |
| 1.6 | Videos | Done. The original intro, logo, trophy and fruit videos, converted once with FFmpeg on the player's machine. |
| 1.7 | Polish | Done. The original loading screen, a lap-records table, and button prompts that follow keyboard or controller. |

Still open from the original:

- **Cheats.** The original's menu files include a cheats screen and icons such as Lunar, Glider, Sticky and Hover, which the fruit awards probably unlocked. What each one did still needs working out.

## Phase 2: enhance it

| # | Feature | State |
|---|---|---|
| 2.1 | Graphics settings | Started. Options has anti-aliasing and a quality setting each for lighting, track detail and effects. Still to come: render scale with FSR, field of view for ultrawide, HDR output. |
| 2.2 | Modern lighting | Done. Cars are lit to match each track's original light, with shadows, shade under bridges and in tunnels, reflections in the paint, and floodlights on the night Speedway. Next: glowing lamps. |
| 2.3 | Wheel effects | Done. Dust, snow spray, tyre smoke, skid marks and exhaust, coloured by the ground and the track's light. Still to come: sparks on scrapes, and weather. |
| 2.4 | Cockpit view | Done. All seven cars have their own dashboard with working gauges and a rear-view mirror (F4 turns the mirror off). |
| 2.5 | Car damage and dirt | Optional. Dirt and snow building up on the paint, scrapes and bent panels. |
| 2.6 | HD cars | Done. All seven cars rebuilt, with each driver's paint job. Design sheets for each car are in docs/car-sheets. |
| 2.7 | HD tracks | Started. Every track has new ground materials, tyre ruts, stones and grass, new skies, sharper textures, and buildings with new walls and windows. A full rebuild of each track is still the biggest job. |
| 2.8 | Audio touch-ups | A sound mixer, reverb in tunnels, and perhaps better engine loops. |

Any of the new graphics can be switched back to the original in Options.

### Godot features that help

| Feature | What it gives | GPU cost |
|---|---|---|
| DirectionalLight3D with shadows | A real sun, moving car shadows | Medium |
| WorldEnvironment with sky | A sky per track that also lights the scene | Low |
| Tonemapping, glow, colour grading | Bright sun that doesn't blow out, glowing lights at night | Low |
| SSAO and SSIL | Contact shadows, light bouncing off nearby walls | Medium |
| SDFGI | Real-time bounce lighting without baking; the quickest big change on the original art | High (high and ultra presets only) |
| LightmapGI | Baked lighting for the rebuilt HD tracks | Very low at runtime |
| Reflection probes and SSR | Shiny paint, wet roads | Medium |
| Volumetric fog | Light shafts, mist, snow haze | Medium to high |
| Omni and spot lights | Floodlights on the night Speedway, headlights, tunnels | Low per light |
| Decals | Skid marks that stay, dirt and oil patches | Low |
| HDR output | Real brightness on HDR monitors | None |

### Rebuilding HD assets in Blender

The remake can read every original mesh, so each car and track can be exported to Blender as an exact guide to model over. Rebuild only what you see. Keep the original collision, surface data, racing lines and AI data underneath, so the cars handle as they did in 1998.

1. **Export the original** to glTF on your own machine (never into the repo).
2. **Model over it in Blender**, with the same shape and road line and far more detail.
3. **Texture it with PBR materials.** CC0 libraries such as Poly Haven and ambientCG cover the ground surfaces.
4. **Bring it into Godot**, with automatic LODs.
5. **Hook it up**: the new visual mesh replaces the original on screen, while the original collision and data stay.

Start with one simple car and one short track to prove the pipeline. A quicker middle step is AI-upscaling the original textures into a local folder on the player's machine.

New assets made for the remake can live in the repo. So do the finished HD cars and sharpened textures, though they're made from the original's art. The original game's own files stay out.

## Phase 3: more platforms

| Platform | State |
|---|---|
| Windows | Builds and plays. Downloads on the Releases page. |
| Linux | Builds. Not yet tested. Steam installs Powerslide through Proton, and the remake searches Steam's Linux library folders. |
| macOS | Builds, unsigned. Not yet tested. Steam won't install Powerslide on a Mac, so players copy the game folder over from a PC. |
| Android, iPhone | Possible later. They need touch controls, a lighter renderer (Godot's Mobile renderer), and a way to put the player's own Powerslide files on the device. iPhone also needs Apple's signing. |
| Web | Possible later. Godot exports to the web, but it needs the Compatibility renderer, a way to load the player's game files in the browser, and WebSocket or WebRTC networking instead of ENet. |

Network play works across Windows, Linux and macOS: all three can share a lobby when they run the same remake version.

## How network multiplayer works

- **Hosting.** One player hosts on their own PC; there's no server to rent. The original worked the same way.
- **Your car.** Each PC drives its own car with the full physics, so steering always feels instant.
- **Other cars.** Each car's state goes out 30 times a second. The others draw it a tenth of a second behind, blended between updates.
- **The host's job.** The host runs the lobby, the start, the AI cars and the Fox and Hounds rules. Finish times are shared, so every results board agrees.
- **Connecting.** Over the internet, the easy way is a virtual LAN such as Tailscale. Otherwise the host forwards UDP port 27410. A lobby or relay server could come later if more people play. Steam networking is out, because a fan remake can't get its own App ID.

## Other ideas

| Idea | Why |
|---|---|
| Replays and a photo mode | Show off the new lighting. The same recording gives ghosts. |
| Time Trial ghosts | Race a see-through copy of your best lap. |
| Local split screen | Two to four players on one PC. The original never had it. |
| Steering wheels and force feedback | Wheel input is mostly mapping. Force feedback needs a plug-in. |
| Track editor or mods | Load new tracks from a folder, reusing the HD pipeline. |
| Online leaderboards | Best laps per track. Could share a lobby server. |
| Accessibility | Colour-blind HUD options, text size, a camera shake toggle. |
| Automatic build checks | Run the headless tests on every push. |
| Performance budget | Pick a frame-rate target and measure after each Phase 2 step. |
