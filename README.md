# Bodycam: a body camera view for GTA 6

**English** | [Русский](README.ru.md)

This mod makes first person look like body camera footage, as in the game Bodycam. Story mode only.

![A car by the road at night](screenshots/car.jpg)
![Weapon in hand](screenshots/weapon.jpg)
![A frame on an NPC's face](screenshots/face.jpg)

## What it does

- **Camera** moves with the body: footsteps, turns, braking, and bumps when you drive.
- **Lens:** fisheye, dark corners that move, chromatic aberration, slightly soft edges and noise.
- **Weapons** move separately from the camera, with weight, inertia and recoil. Pistols, rifles and shotguns each behave differently.
- **White frames** lock onto NPC faces and track them, up to 30 metres away and up to six faces at once.

## Requirements

- GTA 6, build **1.0.2.1**.
- [ViceHook](https://github.com/0x000NULL/vicehook/releases) with ViceMenu. Tested on **0.38.0**, needs 0.32.0 or newer.
- Tested with VODKA. I haven't tried other loaders.

## Install

Download `bodycam-2.4.2.zip` from [Releases](https://github.com/arefloid/gta6-bodycam/releases/latest). Don't unzip it.

**With the ViceHook installer**
1. Close the game.
2. Drag the zip onto `install.bat` in the ViceHook folder.

**By hand**
1. Close the game and open the zip.
2. Copy `BodycamLens.asi` from the `asi` folder into the `mods` folder, next to `ViceHook.dll`.
3. Copy the `scripts` folder into the same `mods` folder.

It should look like this:

```text
mods\
  ViceHook.dll
  ViceMenu.asi
  BodycamLens.asi
  scripts\bodycam\main.lua, weapon.lua, faces.lua, manifest.ini
```

## Controls

- **F12** turns the mod on and off.
- **F4 > Lua mods > Bodycam** opens the settings.

| Setting | What it changes |
|---|---|
| Body movement | Camera movement on foot |
| Movement in vehicles | Camera movement in a vehicle |
| Movement of the weapon | Movement of the weapon in your hands |
| Fisheye, Fisheye in vehicles | Fisheye on foot and when driving |
| Wide view | How wide the view is |
| Frames on faces | Face frames: On or Off |
| Frames on faces: delay, ms | Lower it if the frame lags behind the face. Raise it if the frame runs ahead |
| Hide the crosshair | Removes the crosshair while you hold a weapon |
| Dark corners, Colour fringe, Soft edges, Sensor noise | Strength of each lens effect |

In VODKA, turn on first person (**F7**) and set the first-person FOV to **119** in the **F10** menu.

## Troubleshooting

- **The mod isn't in the menu:** check that the folder is `mods\scripts\bodycam` and that `main.lua` is in it.
- **The settings are there but the picture looks normal:** `BodycamLens.asi` is missing next to `ViceHook.dll`.
- **Your body or weapon disappears:** press F12. If that doesn't help, close heavy programs, as the game may be out of memory.
- **The camera rises when you look back on a motorcycle:** this is a known issue and isn't fixed yet.

When you report a problem, attach `mods\ViceHook.log`. The mod also saves a few frames for checking in the `mods` folder: `bodycam-check.png`, `bodycam-face.png` and `bodycam-gun.png`. You can delete them.

## Uninstall

Close the game, then delete `BodycamLens.asi` and the `scripts\bodycam` folder. If you used the installer, run `install.bat -RemoveMod bodycam`.

## Build from source

The source is in the `source` folder. The Lua part needs no build. For `BodycamLens.asi`, open **x64 Native Tools Command Prompt for VS 2022**, set the path to the SDK folder from the ViceHook release and run `build.bat`:

```bat
set VICEHOOK_SDK=C:\ViceHook\SDK
source\plugin\build.bat
```

## License

[MIT](LICENSE)
