# Bodycam: вид с нательной камеры для GTA 6

Мод превращает вид от первого лица в запись с нательной камеры, как в игре Bodycam. Только для сюжетного режима.

*[English below](#english)*

![Ночь, машина на обочине](screenshots/car.jpg)
![Оружие в руках](screenshots/weapon.jpg)
![Рамка на лице NPC](screenshots/face.jpg)

## Что он делает

- **Камера** двигается вместе с телом: шаги, повороты, торможение и кочки за рулём.
- **Объектив:** рыбий глаз, тёмные подвижные углы, хроматическая аберрация, лёгкое размытие краёв и шум.
- **Оружие** двигается отдельно от камеры: у него есть вес, инерция и отдача. Пистолет, винтовка и дробовик ведут себя по-разному.
- **Белые рамки** захватывают лица NPC и следят за ними: до 30 метров, до шести лиц сразу.

## Что нужно

- GTA 6, сборка **1.0.2.1**.
- [ViceHook](https://github.com/0x000NULL/vicehook/releases) вместе с ViceMenu. Проверено на версии **0.38.0**, нужна не ниже 0.32.0.
- Мод проверен с VODKA. С другими загрузчиками я его не проверял.

## Установка

Скачайте `bodycam-2.4.2.zip` со страницы [Releases](https://github.com/arefloid/gta6-bodycam/releases/latest). Распаковывать не нужно.

**Через установщик ViceHook**
1. Закройте игру.
2. Перетащите архив на `install.bat` в папке ViceHook.

**Вручную**
1. Закройте игру и откройте архив.
2. Скопируйте `BodycamLens.asi` из папки `asi` в папку `mods`, туда, где лежит `ViceHook.dll`.
3. Скопируйте папку `scripts` в ту же папку `mods`.

Должно получиться так:

```text
mods\
  ViceHook.dll
  ViceMenu.asi
  BodycamLens.asi
  scripts\bodycam\main.lua, weapon.lua, faces.lua, manifest.ini
```

## Управление

- **F12** включает и выключает мод.
- **F4 > Lua mods > Bodycam** открывает настройки.

| Настройка | Что меняет |
|---|---|
| Body movement | Движение камеры пешком |
| Movement in vehicles | Движение камеры в машине |
| Movement of the weapon | Движение оружия в руках |
| Fisheye, Fisheye in vehicles | Рыбий глаз пешком и за рулём |
| Wide view | Ширина обзора |
| Frames on faces | Рамки на лицах: On или Off |
| Frames on faces: delay, ms | Если рамка отстаёт от лица, уменьшите. Если забегает вперёд, увеличьте |
| Hide the crosshair | Убирает прицел, когда оружие в руках |
| Dark corners, Colour fringe, Soft edges, Sensor noise | Тёмные углы, цветная кайма, размытие краёв, шум |

В VODKA включите вид от первого лица (**F7**) и поставьте угол обзора первого лица **119** в меню **F10**.

## Если что-то не так

- **Мод не появился в меню:** проверьте, что папка называется `mods\scripts\bodycam` и в ней лежит `main.lua`.
- **Настройки есть, а картинка обычная:** рядом с `ViceHook.dll` нет `BodycamLens.asi`.
- **Пропало тело или оружие:** нажмите F12. Если не помогло, закройте тяжёлые программы: игре может не хватать памяти.
- **Камера поднимается, когда оглядываешься на мотоцикле:** это известная проблема, пока не исправлена.

Когда пишете об ошибке, приложите `mods\ViceHook.log`. Мод сам сохраняет в папку `mods` несколько кадров для проверки: `bodycam-check.png`, `bodycam-face.png`, `bodycam-gun.png`. Их можно удалить.

## Удаление

Закройте игру, удалите `BodycamLens.asi` и папку `scripts\bodycam`. Если ставили через установщик: `install.bat -RemoveMod bodycam`.

## Сборка из исходников

Исходники лежат в папке `source`. Lua-часть собирать не нужно. Для `BodycamLens.asi` откройте **x64 Native Tools Command Prompt for VS 2022**, укажите папку SDK из релиза ViceHook и запустите `build.bat`:

```bat
set VICEHOOK_SDK=C:\ViceHook\SDK
source\plugin\build.bat
```

---

## English

A body camera look for first person in GTA 6, story mode only: a moving camera, fisheye lens, dark corners, weapons with weight and recoil, and white frames that track NPC faces.

**You need** game build 1.0.2.1 and [ViceHook](https://github.com/0x000NULL/vicehook/releases) with ViceMenu (tested on 0.38.0, 0.32.0 or newer). Tested with VODKA only.

**Install:** get the zip from [Releases](https://github.com/arefloid/gta6-bodycam/releases/latest), close the game and drop `bodycam-2.4.2.zip` on ViceHook's `install.bat`. By hand: copy `BodycamLens.asi` from the zip's `asi` folder and the whole `scripts` folder into `mods`, next to `ViceHook.dll`.

**Use:** F12 turns the mod on and off. Settings are in F4 > Lua mods > Bodycam. In VODKA, turn first person on (F7) and set its FOV to 119 (F10).

**Uninstall:** delete `BodycamLens.asi` and `scripts\bodycam`.
