# Third-party software

ZeroAI Glass itself is MIT-licensed. The installer downloads these projects when you run it. They are not stored in this repository, and each keeps its own licence.

| Project | Author | Licence | Used for |
| --- | --- | --- | --- |
| [WhiteSur GTK theme](https://github.com/vinceliuice/WhiteSur-gtk-theme/tree/d5782652d412137e26fb8ff55b55a5572e4c6995) | Vince Liuice and WhiteSur developers | [MIT](https://github.com/vinceliuice/WhiteSur-gtk-theme/blob/d5782652d412137e26fb8ff55b55a5572e4c6995/COPYING) | Window, app and dock styles |
| [WhiteSur icon theme](https://github.com/vinceliuice/WhiteSur-icon-theme/tree/73d8040da51a9ed74e47c7366e7e9ff437601a5c) | Vince Liuice | [GPL-3.0](https://github.com/vinceliuice/WhiteSur-icon-theme/blob/73d8040da51a9ed74e47c7366e7e9ff437601a5c/COPYING) | Icons |
| [WhiteSur cursors](https://github.com/vinceliuice/WhiteSur-cursors/tree/e190baf618ed95ee217d2fd45589bd309b37672b) | Vince Liuice | [GPL-3.0](https://github.com/vinceliuice/WhiteSur-cursors/blob/e190baf618ed95ee217d2fd45589bd309b37672b/LICENSE) | Mouse cursors |
| [Inter](https://rsms.me/inter/) | Rasmus Andersson | SIL Open Font License 1.1 | Interface font (Ubuntu package `fonts-inter`) |
| [JetBrains Mono](https://www.jetbrains.com/lp/mono/) | JetBrains | SIL Open Font License 1.1 | Terminal font (Ubuntu package `fonts-jetbrains-mono`) |
| [Plank](https://launchpad.net/plank), [picom](https://github.com/yshui/picom) | their authors | GPL-3.0 / MPL-2.0 and MIT | Dock and compositor (Ubuntu packages) |

The licences above are those of the exact versions the installer pins. WhiteSur's own installers don't copy their licence files, so ZeroAI Glass does: the GTK theme's `COPYING` goes into each `~/.themes/WhiteSur-*` folder, the icon theme's `COPYING` and `AUTHORS` into each `~/.local/share/icons/WhiteSur*` icon folder, and the cursors' `LICENSE` into `~/.local/share/icons/WhiteSur-cursors`.

The installer makes a copy of the dock style from the WhiteSur GTK theme, named `ZeroAI-Glass`, with darker and more solid colours. The copy is made on your computer at install time, stays under the MIT licence of its source, and keeps that licence's notice in `~/.local/share/plank/themes/ZeroAI-Glass/COPYING`.

The *Refraction* wallpaper was created for the Aurora 2050 theme by the same author and is included here under the MIT licence.

macOS is a trademark of Apple Inc. This project has no connection to Apple. "Mac-style" describes the general look only.
