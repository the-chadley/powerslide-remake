# Car rebuild pipeline

Turns an original Powerslide car into a modern model. Inputs are the player's own game files only.

    python car.py pickup

Needs: ComfyUI with the TRELLIS.2 and BiRefNet nodes, Blender 5.3, Godot 4.7, Powerslide installed, and Python with Pillow and NumPy.

| Stage | What it does | Time |
|---|---|---|
| `game` | pictures and measurements of the original car, taken in the remake | 5 s |
| `views` | Qwen-Image-Edit-2511 repaints six pictures; BiRefNet cuts them out | 2.5 min |
| `mesh` | TRELLIS.2 makes one 3D model from the 3/4 front picture, one from the 3/4 rear | 16 min |
| `finish` | Blender joins them, splits off the wheels, fits the game's measurements, reduces, paints, exports | 1 min |

Copy a finished car into the game's `hd_cars/<car>/` folder (also ignored by git) to see it.

Results go to `$CAR_WORK/<car>/build_nb/` (`build/` from Qwen); the finished car is `4_final/<car>.glb` with nodes `Body`, `WheelFront`, `WheelRear` (wheels: right-hand side, outer face +X; turn 180 degrees about Y for the left).

Useful options: `--only STAGE`, `--from STAGE`, `--steps 20` (slower, finer pictures), `--seed N`, `--views rear top`, `--meshes rear34`, `--build FOLDER` (work elsewhere). Rerunning a stage overwrites its earlier results.

## A new car
Copy `cars/pickup.json` and change it:
- `folder`, `skin`: the game's names
- `look`: the finish, in words. Don't give a style picture: it makes 2511 move the camera.
- `view_notes`: corrections for one view, if it misreads something
- `graft_y`: where the rear model takes over (negative = behind the middle; game units)
- `graft_above`: `[y, z]`, also keep rear-model parts behind y and above z (the pickup's struts)
- `paint_from_to`: limit a picture's paint to a stretch of the car, when it lands on the wrong part
- optional: `body_tris` (50000), `wheel_tris` (5000), `metal` (.15), `tyre_inset` (.42)

The Pickup's `graft_*` and `paint_from_to` values were set by eye, and each car will need its own.

## Settings
Environment variables: `COMFY` (ComfyUI's address, default `http://127.0.0.1:8188`), `CAR_WORK` (where pictures and models go, default `out/cars`, which git ignores), `GODOT`, `BLENDER` (default: on the path).
The workflows called are in `workflows/`.

Never put game files, or pictures made from them, in the git repo.
Finishing also makes the car take the game's light properly: studio light and lamp spots are taken out of the pictures (`relight`, .6), the colours are strengthened (`saturation`, 1.6), and bare metal, roughness, surface detail and contact shading come from the detailed model (`metal`, .35).

`--source nanobanana` (the default) cuts the views out of `<car>/nanobanana/*_nanobanana3_sheet.jpg`, plus `_rear34` and `_side` if there; work goes in `<car>/build_nb`. `--source qwen` uses the Qwen stage and `<car>/build`. Nano Banana-only settings go under `"nanobanana"` in the car file, including `warp` (`{"rear": [model height, picture height]}` as fractions, to line a picture up).

Wheels are made, not generated (`blender/wheels.py`): `"wheels": {"width": [front, rear], "rim": [share of radius], "tread": "offroad|road|slick"}`, or `{"generated": true}` to keep the generated ones. `"pictures": 0` keeps the paint the model came with (cleaner on curvy cars); 1 (the default) paints the pictures on (sharper on boxy ones). `"detail"` models one part by itself from a close-up and fits it in (see the Pickup's engine).

The other drivers: `python liveries.py <car>` recolours the finished car in each driver's colours (liveries/<car>.json), laid out as on the original. Run it after every finish, then copy `4_final/skins` into the game's `hd_cars/<car>/`.
