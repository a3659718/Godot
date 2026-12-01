# Tunnel Breach 2.5D — Godot 4.3+ (Android, Mobile renderer)

Open `project.godot` in Godot 4.3 or newer and press F5. On desktop, mouse clicks are turned into
touches, so both joysticks work with the mouse (one at a time). WASD moves, and the arrow keys aim
and fire.

## Scene tree

```
Main (Node3D)                                   scenes/Main.tscn
├── WorldEnvironment                            custom-color background + ambient (tweened)
├── Sun (DirectionalLight3D)                    shadow OFF (only the flashlight casts shadows)
├── TunnelCycleManager (Node)  [tunnel_cycle]   TunnelCycleManager.gd
├── TrainCar (Node3D)                           TrainCarBuilder.gd  (builds everything below at runtime)
│   ├── CarBody (StaticBody3D, layer World)     floor/walls/seats as BoxMesh + BoxShape3D
│   ├── CoverPoints (Node3D)
│   │   └── Marker3D ×N  [cover_point]          both sides of each seat row
│   ├── SeatBacks (MultiMeshInstance3D)         1 draw call
│   ├── SeatCushions (MultiMeshInstance3D)      1 draw call
│   └── SlidingDoor_0 (Node3D)                  SlidingDoor.gd
│       ├── AnimatableBody3D (layer World)      blocks movement, bullets and line of sight while closed
│       └── Area3D (mask Player|Enemy)          opens the door
├── BulletPool (Node3D)  [bullet_pool]          BulletPool.gd (pre-built tracers + flashes + 1 OmniLight)
├── Player (CharacterBody3D, layer 2) [player]  scenes/Player.tscn, Player.gd
│   ├── CollisionShape3D (Capsule 1.7m)
│   ├── Body (MeshInstance3D Capsule)
│   └── AimPivot (Node3D, y=1.3)                rotated on Y by the right stick
│       └── Gun (MeshInstance3D Box)
│           └── Muzzle (Marker3D)
│               └── Flashlight (SpotLight3D)    shadow_enabled = true (the only shadow caster)
├── Enemies (Node3D)
│   └── Enemy1..5 (CharacterBody3D, layer 3) [enemies]   scenes/Enemy.tscn, EnemyAI.gd
│       ├── CollisionShape3D (Capsule, resized when crouching)
│       ├── Body (MeshInstance3D)
│       ├── AimPivot → Gun → Muzzle
│       └── SightRay (RayCast3D, enabled=false, force-updated on demand, mask World|Player)
├── CameraRig (Node3D)  [camera_rig]            CameraRig.gd: follows on Z, sway, shake
│   └── Camera3D                                 fixed angled offset (8.5, 12.5, 0)
└── HUD (CanvasLayer)                           HUD.gd
    ├── MoveStick (Control, left half) [move_stick]   VirtualJoystick.gd
    ├── AimStick (Control, right half) [aim_stick]    VirtualJoystick.gd (fire ring at 75%)
    ├── HealthBar (ProgressBar)
    ├── EnemyLabel / PhaseLabel / WarningLabel / CenterLabel (Label)
```

`[name]` = group. Nodes find each other through these groups, so you don't have to wire NodePaths
by hand.

## Physics layers

| Layer | Bit | Used by |
|---|---|---|
| 1 World | 1 | car body, seats, doors |
| 2 Player | 2 | player |
| 3 Enemy | 4 | enemies |

Bullets are not physics bodies. Each tick, every bullet casts a ray with a mask for its team:
player bullets use World|Enemy and enemy bullets use World|Player. Friendly fire can't happen, and
fast bullets can't pass through thin geometry between ticks.

## How cover works

- Bullets fly flat at chest height (1.3 m). Seats are waist-high (1.0 m), so they don't stop bullets.
- A crouched enemy shrinks its capsule to 0.9 m. That's below the bullet line, so it's safe.
- The AI only crouches at a `cover_point` that has a seat between it and the threat. It checks this
  with a ray at 0.5 m. If the player flanks, the cover stops being valid and the enemy moves.
- To shoot, the enemy has to stand up and peek, which leaves it exposed. Player tactic: flank, or
  wait for the peek.

## Enemy FSM

```
PATROL ──(sees player / takes damage / squad callout)──► TAKE_COVER
TAKE_COVER: run to cover → crouch for 1.0–2.2 s → still valid? ──► AIM_AND_FIRE
                                               └ flanked ──► find new cover
AIM_AND_FIRE: stand → aim 0.45 s → 3-round burst → back to TAKE_COVER
                                            └ no cover anywhere → keep shooting in the open
Any state: target not seen for longer than lose_target_time ──► PATROL (around the last known position)
```

How far an enemy can see: `lerp(16 m, 3.5 m, darkness)`. It's the full 16 m when the enemy is
inside the flashlight cone, or for 0.6 s after the player fires (the muzzle flash gives them away).

## Mobile performance notes

- One shadow-casting light, the flashlight. It's turned off completely in daylight, so its shadow
  pass isn't rendered then. The sun casts no shadow.
- No runtime instancing: bullets, flashes and the flash light are all built in `_ready()`.
  Bullets move in one loop with no script per bullet.
- Seats use a MultiMesh, BoxMesh resources are shared, and the car is one StaticBody3D. No CSG at
  runtime.
- AI perception runs every 0.15 s and is staggered across enemies. RayCast3D is updated only when
  needed.
- HUD labels change only when their value changes.
- `Input.vibrate_handheld()` needs **VIBRATE** turned on. Go to Project → Export → Android →
  Permissions and tick `Vibrate`.

## Web version (GitHub Pages)

Play: **https://a3659718.github.io/Godot/** (works on desktop and phone browsers; touch joysticks on mobile,
mouse-drag or WASD + arrow keys on desktop).

- Web uses the **Compatibility (WebGL 2)** renderer through the per-platform override
  `rendering/renderer/rendering_method.web="gl_compatibility"`. Android still uses the Mobile renderer.
- The `Web` export preset is **single-threaded** (`variant/thread_support=false`). That lets it run on
  GitHub Pages, which can't send the COOP/COEP headers a threaded build needs.
- `build/.gdignore` stops Godot from importing exported files back into the project.

Rebuild and publish (needs the Godot 4.3 web export templates installed):

```powershell
godot --headless --path . --export-release "Web" build/web/index.html
```

Then commit the contents of `build/web/` (plus an empty `.nojekyll`) to the `gh-pages` branch.

## Android export checklist

1. Install the Android export templates and set up the SDK/JDK under Editor Settings → Export → Android.
2. Export preset: Mobile renderer (already set), ETC2/ASTC (already set), the `Vibrate` permission,
   and Landscape orientation (set to sensor landscape).
3. For the extra "Mobile" stretch, use `display/window/stretch/aspect = expand` (already set), so
   the HUD fits any screen aspect.
