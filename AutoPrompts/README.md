# Auto Prompts

Button prompts switch between controller and keyboard by themselves, depending on which one you used last. Armored Core VI normally makes you pick one in the options.

- A small program that runs beside the game and closes with it. It flips the game's own prompt setting in memory, so the prompts change right away, in menus and during missions.
- **Controller:** a button, a trigger or a real stick push. Stick drift doesn't count. **Keyboard and mouse:** a key, a click or a proper mouse movement. A small bump of the mouse doesn't count.
- It only reacts while the game is in front, and doesn't record which keys you press.
- It overrides the prompt choice in the game's options while it runs.

## Tested with

- `armoredcore6.exe` 1.9.0.0, solo without the anti-cheat, with a DualSense Edge over Bluetooth.
- Written for the normal DualSense, a USB cable and Xbox (XInput) controllers too, but not tried with them. Not tried in co-op either.
- Made for that one game version. After a game update it does nothing until the place of the setting is found again.

## Building

Run `build.bat`. It uses the C# compiler that comes with Windows, so there is nothing to install. `AC6-Prompts.exe -test` checks how controller reports are read and writes the result to `AC6-Prompts.log`.

## Using it

Start `AC6-Prompts.exe`, then start the game without the anti-cheat within 5 minutes. Or put it next to `armoredcore6.exe`: [`FrameLimitLauncher`](../FrameLimitLauncher) then starts it for you. `AC6-Prompts.log`, beside the program, says whether it is active and why not.

## After a game update

`FindSetting.exe` finds a setting in memory by comparing looks at it while you switch it by hand. It only reads the game. How to use it is at the top of its source. The setting is a number, 1 for keyboard and 0 for controller, 4 bytes into a block that the game points to at `armoredcore6.exe+0x4E03728`.

## License

MIT, see `LICENSE`.
