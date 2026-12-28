#!/usr/bin/env python3
"""Read or change one setting in a Chrome-family Preferences file: browser.custom_chrome_frame.

When it is true (the browser's default on Linux), Chrome draws its own title bar and
marks an invisible shadow border around the window (_GTK_FRAME_EXTENTS). Chrome keeps
that border in full screen, and xfwm4 leaves it out of the window's clickable area, so
clicks along the bottom edge fall through to the dock under it. With false, Chrome uses
the window theme's title bar and full screen is clickable to the last row.

  browser-frame.py get FILE          prints true, false or __unset__
  browser-frame.py set FILE VALUE    VALUE is true, false or __unset__ (removes the key)

The file is rewritten only when the value changes, compactly and in the same key order,
as Chrome writes it. Only edit it while that browser profile is closed.
"""
import json
import os
import sys
import tempfile


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def get(prefs):
    browser = prefs.get("browser")
    if isinstance(browser, dict) and isinstance(browser.get("custom_chrome_frame"), bool):
        return "true" if browser["custom_chrome_frame"] else "false"
    return "__unset__"


def main(argv):
    if len(argv) < 3 or argv[1] not in ("get", "set") or (argv[1] == "set" and len(argv) != 4):
        sys.exit(__doc__)
    path = argv[2]
    prefs = load(path)
    if argv[1] == "get":
        print(get(prefs))
        return
    value = argv[3]
    if value not in ("true", "false", "__unset__"):
        sys.exit("VALUE must be true, false or __unset__")
    if get(prefs) == value:
        return
    browser = prefs.get("browser")
    if not isinstance(browser, dict):
        browser = prefs["browser"] = {}
    if value == "__unset__":
        browser.pop("custom_chrome_frame", None)
        if not browser:
            del prefs["browser"]  # it was added for this setting alone
    else:
        browser["custom_chrome_frame"] = value == "true"
    folder = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".Preferences.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(prefs, f, separators=(",", ":"), ensure_ascii=False)
        os.chmod(tmp, os.stat(path).st_mode & 0o777)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


if __name__ == "__main__":
    main(sys.argv)
