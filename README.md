# TEMPO — Match His Tempo (Roblox)

Autoplay + accuracy control UI for **Match His Tempo** (place `111601589237975`).

Made by Penguin Mafia · Discord: `thepenguinmafia`

## Load

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/ThePenguinMafia/MatchHisTempo/main/MatchHisTempo.luau"))()
```

Paste it into your executor while Match His Tempo is open.

## Features

- **AUTO PLAY** toggle: presses the lane keys for you and ducks when the conductor throws a chair.
- **PRESET** dropdown: `FLAWLESS`, `CLEAN`, `HUMAN`, `CUSTOM`.
  - Pick `CUSTOM` to use your saved custom values.
  - Drag any slider while on a named preset: the preset values are copied into `CUSTOM` and the preset switches to `CUSTOM`.
- **Sliders**
  - `GREAT %` (0-30), `GOOD %` (0-30), `MISS %` (0-15): chance for each note to get that judgment. Everything else is Perfect.
  - `JITTER` (0-30 ms): random timing noise added to each hit.
  - `OFFSET` (-30..+30 ms): shifts every hit. Positive = later.
- **STATUS** tab: engine state, session, the **song** being played, the **solo instrument** in that round (with `(YOU)` when it is your solo), queue, hits, duck, hotkey.
- `RightShift` shows/hides the window. `-` minimizes to a small `T` icon (drag it, click it to restore). Drag the title bar to move the window. `x` unloads the script.
- Settings (`AUTO PLAY`, selected preset, custom values) are saved to `TEMPO/config.json` in your executor workspace (or `tempo_config.json` in the workspace root if the folder cannot be made) and loaded next time.

## Presets

| Preset | GREAT | GOOD | MISS | JITTER | OFFSET |
| --- | --- | --- | --- | --- | --- |
| FLAWLESS | 0% | 0% | 0% | 6 ms | 0 ms |
| CLEAN | 10% | 3% | 0% | 15 ms | 0 ms |
| HUMAN | 18% | 7% | 2% | 24 ms | 0 ms |
| CUSTOM | your values | your values | your values | your values | your values |

## Notes

- Keep the Roblox window focused while playing. When the window loses focus, frames slow down and hits can land late (Great or Miss).
- Hold notes always count as Great when they finish. That is a game rule, not a miss.
- The solo row shows the instrument the game picked for the round (`solo.seat`). If the solo belongs to the player "You", it adds `(YOU)`.
- The UI layout is adapted from Sakizu AutoPlay (github.com/XuYuwan/Sakizu). Game binding, timing engine and judgment roll are original.
- Use at your own risk. This is a cheat for a Roblox game, and game updates can break it.
