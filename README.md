# Editing plugins

[Screen Refilm](screen-refilm/README.md) makes a clip look as if it was filmed from a screen. It works in DaVinci Resolve and other OpenFX editors, and as a command.

## Install

| | Mac and Linux | Windows |
| --- | --- | --- |
| Install | `sh setup.sh` | `powershell -ExecutionPolicy Bypass -File setup.ps1` |
| Upgrade | `sh upgrade.sh` | `powershell -ExecutionPolicy Bypass -File upgrade.ps1` |

Run these in this folder. Setup builds and tests the plugin and the command, installs both and then deletes the build files. The plugin folder belongs to the system, so you are asked for permission once. Upgrading does nothing when there is nothing new; `--check` (`-Check`) only looks.
