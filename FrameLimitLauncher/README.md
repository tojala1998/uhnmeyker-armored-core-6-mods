# Frame Limit Launcher

Starts the game borderless with a frame limit that fits your screen's refresh rate, above the game's own 120 FPS.

- Reads the refresh rate and resolution of the Windows main display each time. It never changes a display setting.
- **Above 60 Hz it assumes the screen has VRR** (G-Sync or FreeSync) and limits a little under the refresh rate: 3 FPS under up to 150 Hz, 7 above that. For example, 120 Hz gives 117, 144 Hz gives 141 and 165 Hz gives 158. No VRR? Add `-NoVrr` to the line in the `.cmd` file to use the refresh rate itself.
- At 60 Hz and below it uses the game's own 60 or 30 FPS setting and leaves memory alone.
- Cutscenes that the game locks to 60 FPS stay at 60.
- It sets the screen mode, resolution and frame rate in the game's `GraphicsConfig.xml`, and keeps a copy of the first one as `GraphicsConfig.xml.before-autolaunch.bak`.

## Installing

Copy the three files from `Source` next to `armoredcore6.exe`. Start the game once the normal way first, so its graphics settings exist, and keep Steam open.

- `Launch AC6 - Regular.cmd`: solo, offline, without the anti-cheat.
- `Launch AC6 - Co-op.cmd`: through Yui's co-op mod, which you need to install yourself (`ac6_for_coop_launcher.exe` and the `AC6Coop` folder).

For the official online game, start it from Steam as usual. `AC6-AutoLaunch.log` says what was done. Add `-DryRun` to see what it would do without changing or starting anything.

If [`AutoPrompts`](../AutoPrompts) is in the same folder, it is started too.

## Tested with

- `armoredcore6.exe` 1.9.0.0, solo, 2560x1440 at 144 Hz: a steady 140 to 141 FPS in menus and missions.
- The limit is not tried in a real co-op session, or above 144 Hz. If the game is updated and the spot can't be found, the game just runs at its own 120 FPS setting.

## Credits

The idea of replacing the game's fixed 120 FPS time step comes from [Armored-Core-6-FPS-Unlock](https://github.com/Kel-Kay/Armored-Core-6-FPS-Unlock) by Kel-Kay.

## License

MIT, see `LICENSE`.
