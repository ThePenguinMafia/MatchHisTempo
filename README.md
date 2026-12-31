# TEMPO

Autoplay and accuracy UI for Match His Tempo (Roblox, place `111601589237975`).

Made by Penguin Mafia. Discord: `thepenguinmafia`

## Load

Run this in your executor while Match His Tempo is open:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/ThePenguinMafia/MatchHisTempo/main/MatchHisTempo.luau"))()
```

## What it does

- **Auto Play** presses the lanes for you and ducks when the conductor throws a chair. It calls the game's own lane handlers, so changing your keybinds in the game does not break it. While you are spectating, or someone else is doing a solo, it sends nothing.
- **Presets**: `FLAWLESS`, `CLEAN`, `HUMAN`, `CUSTOM`. Pick `CUSTOM` to use the values you saved. If you drag a slider while a named preset is selected, its values get copied into `CUSTOM` and the preset switches to `CUSTOM`.
- **Sliders**:
  - `GREAT %` (0-30), `GOOD %` (0-30), `MISS %` (0-15) - chance per note for that judgment. The rest are Perfect.
  - `JITTER` (0-30 ms) - random timing noise on each hit.
  - `OFFSET` (-30 to +30 ms) - moves every hit. Positive is later.
- **STATUS tab**: engine state (`PLAYING`, `SPECTATING`, `IDLE`, `WAITING`), session, current song, solo instrument (`(YOU)` if it is yours), real counts (`P` perfects, `G` greats, `M` misses), streak (current / best), dodge (`dodged / (dodged + chairs hit)`), queue, auto timing offset, duck, hotkey.
- **CONFIG tab**: `PANIC KEY` (default `Right Ctrl`) and `AUTO SAVE`.
- **Panic key** turns Auto Play off and lets go of held keys. To change it, click the `PANIC KEY` row, then press the key you want. `Esc` cancels. Lane keys are rejected.
- **Auto timing**: while `GREAT`, `GOOD` and `MISS` are all 0, the script learns your timing offset from the game's judged offsets and puts it on the `TIMING` row. Moving the `OFFSET` slider resets it.

Other controls: `RightShift` hides or shows the window. `-` shrinks it to a small `T` (drag it around, click to restore). Drag the title bar to move the window. `x` unloads the script.

Settings (Auto Play, preset, custom values, panic key, auto save) go to `TEMPO/config.json` in your executor workspace. If that folder cannot be created, it uses `tempo_config.json` in the workspace root instead. They load again next time. With `AUTO SAVE` off, changes stay in memory until you turn it back on.

## Presets

| Preset | GREAT | GOOD | MISS | JITTER | OFFSET |
| --- | --- | --- | --- | --- | --- |
| FLAWLESS | 0% | 0% | 0% | 6 ms | 0 ms |
| CLEAN | 10% | 3% | 0% | 15 ms | 0 ms |
| HUMAN | 18% | 7% | 2% | 24 ms | 0 ms |
| CUSTOM | saved | saved | saved | saved | saved |

## Credits

The UI shell comes from **Sakizu AutoPlay** by Sakizu (XuYuwan): https://github.com/XuYuwan/Sakizu. The window layout, tabs, sliders, footer animation and general look are adapted from it. All the Match His Tempo logic (lane hooks, timing, judgment roll, auto-duck, status and config) is written for this script.

## Notes

- Keep the Roblox window focused. If it loses focus, frames slow down and hits can land late (Great, or a Miss).
- Hold notes always score Great when they finish. That is the game's rule, not a bug here.
- The solo row shows the instrument the game picked (`solo.seat`). If it is your solo, it gets `(YOU)`.
- If you bind a lane key to `RightShift`, the hide/show hotkey stays out of the way.
- While spectating or watching someone else's solo, `ENGINE` shows `SPECTATING` and no presses are sent.
- You need `getconnections` and `getupvalues` in your executor (Potassium, Synapse and most desktop executors have them). Without them you get an `UNSUPPORTED EXECUTOR` notice and Auto Play stays off.
- If a game update changes something the script needs, it shows a `GAME CHANGED` notice and stops instead of throwing errors.
- Use at your own risk. It is a cheat for a Roblox game, and updates can break it.
