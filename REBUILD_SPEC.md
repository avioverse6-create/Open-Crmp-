# GTA-era mobile rebuild specification

This branch is the clean rebuild track. The original `main` branch is retained as a rollback/reference point; no original files are deleted from it.

## Visual target
- GTA III / GTA San Andreas-era game-art presentation.
- Small, hand-authored diffuse/albedo textures and texture atlases; target 128x128–512x512 where appropriate.
- Textures are game artwork, not photorealistic scans or 2K/4K PBR sets.
- Textured, properly shaped 3D meshes; low-resolution textures do not mean low-poly geometry.
- No Kenney assets, no Kenney-like art direction, no primitive placeholder city in the final build.

## World layout
1. First playable location: compact lived-in settlement with a player home and one parked personal car.
2. Connected outskirts: long driveable road through a populated wasteland with hills, rock formations, vegetation and roadside details.
3. No ambient pedestrian crowd in the first playable build.

## Player and vehicle
- Third-person humanoid with a proper rig and a complete locomotion animation set.
- Character selection must work with compatible humanoid rigs; incompatible rigs must be rejected cleanly rather than silently breaking.
- Third-person camera with adjustable follow distance and collision handling.
- One player vehicle at spawn, with wheel animation, engine/exhaust audio, stable entry/exit and mobile driving controls.

## Mobile UI and performance
- Touch-first virtual stick and icon-based action controls; no text-only placeholder buttons.
- Responsive layout and safe-area handling.
- Android / Godot 4.3 Compatibility renderer.
- Performance target: stable 60 FPS on supported devices, using texture compression, mipmaps, atlas/material batching, visibility ranges, LODs and bounded physics/audio processing.
- No claim of universal 60 FPS or zero bugs without device testing.

## Asset policy
- Use ready-made game assets with clear licenses and attribution records.
- Never reuse proprietary GTA/Black Russia game files without permission.
- Prefer compact diffuse textures and atlases; avoid unnecessary normal/roughness/metallic maps.
- Every imported asset must be checked for format compatibility, scale, UVs, rig, animation names, license and mobile cost before integration.

## Milestones
1. Replace the old prototype scene and gameplay scripts with a clean boot scene and world composition.
2. Integrate and validate the settlement environment and texture set.
3. Add the player rig, animation controller and adjustable camera.
4. Add the spawn vehicle and mobile driving.
5. Build the icon-based HUD and audio mix.
6. Profile on Android, fix regressions, then produce a test APK only when requested.
