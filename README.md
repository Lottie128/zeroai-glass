# ZeroAI Glass

A Mac-style look for **Xubuntu**, with a Control Center for Wi-Fi, Bluetooth, brightness and sound. One command installs it and one command undoes it.

![Dark desktop with the file manager, a terminal and the dock](docs/screenshots/dark.png)

| Control Center | Light mode |
| --- | --- |
| [![Control Center](docs/screenshots/control-center.png)](docs/screenshots/control-center.png) | [![Light mode](docs/screenshots/light.png)](docs/screenshots/light.png) |

<sub>Screenshots from a fresh Ubuntu 26.04 XFCE desktop right after `./install.sh`. The Control Center shows sample names.</sub>

## What you get

- **Mac-style windows**: red, yellow and green buttons on the left, with centred titles.
- **Matching icons, cursors and fonts**: the WhiteSur theme, the Inter font with smooth Mac-like text, and JetBrains Mono in the terminal.
- **A dock** at the bottom of the screen, with Files, Terminal, your browser and Settings.
- **Glass effects**: blurred see-through windows, rounded corners and soft shadows.
- **Control Center** (the ⚙ icon next to the clock):
  - turn Wi-Fi on or off and join a network
  - turn Bluetooth on or off and connect paired devices
  - change your monitor's brightness, also on external monitors
  - set the volume
  - turn on Do Not Disturb
  - switch between Dark and Light mode
- **The *Refraction* wallpaper.**

## Before you start

You need:

- **Xubuntu 24.04 or newer**, or any Ubuntu with the XFCE desktop. This was tested on Xubuntu 26.04 LTS.
- **An internet connection.** The installer downloads the theme.
- **About 300 MB of free disk space.**

It does **not** work on Lubuntu, Kubuntu or standard Ubuntu (GNOME). They use different desktops.

## Install (5 minutes)

1. Open a terminal: press **Ctrl + Alt + T**.
2. Copy these lines, paste them into the terminal with **Ctrl + Shift + V**, and press **Enter**:

   ```bash
   sudo apt install -y git
   git clone https://github.com/Lottie128/zeroai-glass.git ~/zeroai-glass
   cd ~/zeroai-glass
   ./install.sh
   ```

   This puts the files in a folder called `zeroai-glass` in your home folder. Keep that folder: you need it to undo or update.

3. Type **Y** and press **Enter** when it asks you to continue. If it asks for your password, type it and press **Enter**. Nothing appears on screen while you type the password, and that's normal.
4. Wait until you see **ZeroAI Glass is installed.** Your desktop changes while it runs.

If some apps still look old, close and reopen them, or log out and log back in.

## Use it

- **Control Center:** click the ⚙ icon next to the clock. Click a round button to switch it on or off. Click **›** to see networks or devices. Click anywhere else or press **Esc** to close it.
- **Dark or light mode:** use the **Dark Mode** tile in the Control Center.
- **Add an app to the dock:** open the app, right-click its icon in the dock and choose **Keep in Dock**.
- **Brightness on an external monitor:** the slider works when the monitor supports DDC/CI, which most monitors from the last ten years do. If the slider stays grey, turn on "DDC/CI" in your monitor's own menu, then restart the computer once.

## Undo it

```bash
cd ~/zeroai-glass
./uninstall.sh
```

This puts back every setting and file the installer changed: theme, fonts, top bar, wallpaper, dock and any of your own files it replaced. The installer saved each one before changing it. If something can't be put back, it tells you what, keeps the saved copies, and you can run it again.

## Update

```bash
cd ~/zeroai-glass
git pull
./install.sh
```

## Troubleshooting

| Problem | Fix |
| --- | --- |
| "run this as your normal user, not with sudo" | Run `./install.sh` without `sudo` in front. It asks for your password itself when it needs it. |
| "could not download" | Check your internet connection and run `./install.sh` again. Nothing was changed. |
| "this needs the XFCE desktop" | You're on a different desktop. Install Xubuntu, or run `sudo apt install xubuntu-desktop` and choose the Xubuntu session at login. |
| "open a terminal on your desktop and run it there" | You ran it over SSH or from a text console. Run it in a terminal window on the desktop. |
| "the theme did not install" | Check your internet connection and run `./install.sh` again. The log file named in the message says what went wrong. |
| The screen tears or feels slow | Your graphics may not support the glass effects. Run `pkill picom` to switch them off for now, and delete `~/.config/autostart/picom.desktop` to keep them off. |
| The dock is missing after a restart | Run `plank &` once. It starts by itself at every login after that. |
| In full screen, Chrome's bottom edge can't be clicked and the dock wakes up instead | Chrome is drawing its own title bar. Right-click an empty part of the tab bar and tick **Use system title bar and borders**. The installer does this for you, but only for browsers that are closed while it runs. |

## How it works

`install.sh` does the following, in order:

1. Checks that you're in an XFCE session.
2. Installs the few packages it needs with `apt`.
3. Downloads the [WhiteSur](https://github.com/vinceliuice/WhiteSur-gtk-theme) theme, icons and cursors, pinned to tested versions.
4. Changes your XFCE settings. Before each change it records the old value, and it copies any of your own files it would replace. All of this is kept in `~/.local/share/zeroai-glass/`.
5. Sets up the Plank dock and the picom compositor so they start at every login.
   It also switches Chrome, Chromium, Brave, Edge and Vivaldi to the system title bar, for profiles that are closed at the time. Their own title bar leaves an unclickable strip along the bottom of the screen in full screen, where clicks reach the dock instead.
6. Adds the Control Center to the top bar.

Nothing is changed for other users. The only system file it may add is `/etc/modules-load.d/i2c-dev.conf`, one line that lets brightness control load at boot. It's added only if it doesn't exist, and uninstall removes it only if it's unchanged.

The Control Center is a single Python file, `control-center/zeroai-control-center.py`. It uses the standard tools that come with Ubuntu: NetworkManager for Wi-Fi, `bluetoothctl` for Bluetooth, `wpctl` for sound, `ddcutil` for monitor brightness and `xfconf-query` for settings. A Wi-Fi password goes straight to NetworkManager and never appears on a command line.

CI tests every change on a minimal XFCE desktop on Ubuntu 24.04 and 26.04. It sets up a customised desktop, installs twice, uninstalls, and checks that every setting and file is exactly as it was.

## Contributing

Issues and pull requests are welcome. Before you open a pull request, run the same checks as CI:

```bash
shellcheck -x install.sh uninstall.sh lib/state.sh tests/*.sh
python3 -m unittest tests/test_control_center.py
```

To take screenshots without showing your own network or device names, start the Control Center with `ZEROAI_CC_SAMPLE=1`. It then shows made-up names on every page and does not change anything.

## Licence

ZeroAI Glass is released under the [MIT licence](LICENSE). It downloads the WhiteSur theme (MIT), icons (GPL-3.0) and cursors (GPL-3.0) by Vince Liuice. They are not part of this repository. See [NOTICE.md](NOTICE.md).
