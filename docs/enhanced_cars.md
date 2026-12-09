# Enhanced cars

Options > Display > Car models: **Enhanced** (the default) or **Classic**.

Enhanced draws every original car, in its exact original shape, with modern
shading. Everything is made on the player's machine from their own install;
nothing taken from the original files is stored in this repository.

| Part | What happens (`scripts/car/car_enhancer.gd`) |
|---|---|
| Shape | Each original triangle becomes a curved patch of 36 (PN triangles): edges flatter than 50 degrees curve to follow the surface, sharper ones stay crisp creases, and the original corners never move. A body goes from about 700 triangles to about 25,000. Normals are smoothed the same way. Wheel places and physics are untouched, and the node layout (`Body`, `Wheel0`..`Wheel3`) is the same as Classic. |
| Paint | Each driver's 256x256 paint job upscaled 4x to 1024x1024: an AI upscale with Real-ESRGAN when it's installed, otherwise Lanczos with sharpening. |
| Relief | A normal map made from the paint job's brightness, so panel lines, rivets and grilles catch the light. |
| Material | `scripts/car/car_paint.gdshader`: bare-metal areas shine, dark grime is matt, painted panels get a clear coat, plus fine procedural grain and scratches. |

## Real-ESRGAN (optional)

[Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) (BSD 3-clause) gives much
sharper paint than the plain upscale. Download `realesrgan-ncnn-vulkan` for
your platform from its releases page and either put its folder on PATH, unzip
it to `%APPDATA%/Godot/app_userdata/Powerslide Remake/tools/realesrgan/`, or
set `[video] upscaler=<path to realesrgan-ncnn-vulkan(.exe)>` in settings.cfg.

The menus then upscale every paint job in the background, once, into
`%APPDATA%/Godot/app_userdata/Powerslide Remake/hd_cars/` (about a second each
on a graphics card). A race never waits for it: paint jobs not done yet use
the plain upscale until the next race.

## Test

```
godot --headless --path . --script res://tests/enhanced_car_test.gd
```

## Comparing

`tools/car_showroom.gd` renders one car Classic and Enhanced side by side:

```
godot --path . --script res://tools/car_showroom.gd -- --car=mustang --skin=pepper --out=/tmp/mustang
```

## Rebuilt cars

A car can also have a new, original model in `assets/cars/<folder>/`:
`<folder>.glb` with meshes `Body`, `WheelFront` and `WheelRear`, plus
`skins.json` giving each driver's `paint` and `accent` colours. With Car
models set to Enhanced, CarBuilder uses it in place of the smoothed original.
The body keeps the original's centre of gravity as its origin, the wheel nodes
stay at the original's places, and the wheel models are scaled to the radius
in params.str.

The Pickup is the first (pilot). It is built entirely by a Blender script that
matches the original's measured proportions and features but copies no mesh
or texture:

```
blender -b -P tools/blender/build_pickup.py            # writes assets/cars/pickup/pickup.glb
PS_NO_BAKE=1 blender -b -P tools/blender/build_pickup.py  # skip the wear bake (quicker)
```

The script bakes a 2048x2048 wear map (ambient occlusion, crease grime, mud
and streaks) into the body's materials. The body is about 60k triangles and
each wheel about 12k.
