# HD cars

The remake can draw a new, original model in place of an original car. The
physics, wheel places, sounds and AI are untouched: an HD car drives exactly
like the 1998 one. Options > Display > Car models switches between HD and
Classic (the original models) from the next race.

The first HD car is the **Pickup** (`assets/cars/pickup/`), built entirely
by script in Blender (`tools/blender/build_pickup.py`).

## How the game uses an HD car

`CarBuilder` looks for `res://assets/cars/<car folder>/<car folder>.glb`.
If it is there (and Car models is HD), it builds the car from it:

| Node | What it is |
|---|---|
| `Body` | The .glb's `Body` mesh, placed where the original body sat. |
| `Wheel0`..`Wheel3` | Rear right, rear left, front right, front left, at the original wheel places from the car's `params.str`. These stay the wheel contact points that the physics, effects and skid marks use. |
| `WheelN/Model` | The .glb's `WheelFront` or `WheelRear` mesh, turned round for the left side and scaled to the radius in `params.str`. |

Without a .glb, or with Car models on Classic, the original model is built
from the player's install as before. Every variant of a car that shares the
folder (for example `pickup2`, `pickup3`) uses the same HD model.

### Paint

Materials named `Paint` and `Accent` are recoloured per driver from
`skins.json` beside the .glb:

```json
{
	"default": {"paint": "#9e8052", "accent": "#1a1a1c"},
	"punch": {"paint": "#4a2d78", "accent": "#c4211a"}
}
```

Keys are the driver folders under `data/cars/<car>/textures/default/` in the
original (`base`, `chuck`, ...); `default` covers any driver not listed.

### LODs

Godot's importer makes the levels of detail from the .glb automatically
(`meshes/generate_lods`), and shadow meshes too, so a .glb only needs the
full-detail mesh.

## Making an HD car in Blender

1. **Scale and axes.** 1 Blender unit = 1 game unit. +Y is the car's front,
   +Z up, +X the car's right. Export glTF with "+Y up" (the default); the
   car then faces -Z in Godot, as the original does.
2. **Origin.** Model around the original body's origin (its centre of
   gravity in the game's layout). The wheel centres relative to it are
   `wheelbase front/back - centre of gravity` from the car's `params.str`,
   with game (x, y, z) = Blender (x, z, y).
3. **Objects.** `Body` holds everything that doesn't turn. `WheelFront` and
   `WheelRear` are one right-hand wheel each, centred on their own origin,
   axle along X, outer face towards +X. Where they sit in the file doesn't
   matter; the game places them.
4. **Materials.** Name the recolourable ones `Paint` and `Accent`. Plain
   PBR values (base colour, metallic, roughness, clearcoat, emission)
   come across; Blender procedural nodes don't.
5. **Size.** Keep the original's overall length, width and height so the
   car fits its collision. The Pickup body is about 55,000 triangles and each
   wheel about 10,000.
6. **Never** copy an original mesh or texture into the repository. An export
   of the original kept on your own machine is fine as a size guide.

### The Pickup's script

```
blender -b --python tools/blender/build_pickup.py            # writes assets/cars/pickup/pickup.glb
blender -b --python tools/blender/build_pickup.py -- out.glb out.blend   # also save a .blend to edit by hand
blender -b --python tools/blender/preview_car.py -- assets/cars/pickup/pickup.glb /tmp/pickup   # preview renders
```

It builds the body as lofted cross-sections, cuts the bed and wheel arches
with booleans, lays the windows, stripes and panel seams onto the body by ray
casting, and adds the bull bar, lamps, roll cage, flares and wheels as
separate parts.

### Test

```
godot --headless --path . --script res://tests/hd_car_test.gd
```

checks that every HD car builds with the original's node layout and wheel
places, takes each driver's paint, matches the wheel radii, and that Classic
still gives the original.
