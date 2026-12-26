#!/usr/bin/env python3
"""ZeroAI Control Center: a macOS-style quick settings panel for XFCE.

Wi-Fi and Bluetooth (on/off, nearby networks, paired devices), Do Not Disturb,
Dark Mode, volume and a shortcut to Settings. Run it again to close it.
"""
import os, re, signal, subprocess, threading
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gtk, Gdk, GLib

# ZEROAI_CC_SAMPLE=1 shows made-up names (for screenshots and docs) instead of your real network and devices.
SAMPLE = os.environ.get("ZEROAI_CC_SAMPLE") == "1"
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "zeroai-control-center.pid")
WIDTH = 344

DARK = dict(gtk="WhiteSur-Dark-blue", wm="WhiteSur-Dark-blue", icons="WhiteSur-dark")
LIGHT = dict(gtk="WhiteSur-Light-blue", wm="WhiteSur-Light-blue", icons="WhiteSur-light")

CSS = b"""
window { background: transparent; }
.panel { background: rgba(28,30,40,0.80); border-radius: 18px; border: 1px solid rgba(255,255,255,0.10);
         padding: 12px; color: #f2f3f7; }
.panel.light { background: rgba(244,245,250,0.82); color: #1d1f27; border-color: rgba(0,0,0,0.08); }
.tile { background: rgba(255,255,255,0.08); border-radius: 14px; padding: 10px; }
.light .tile { background: rgba(0,0,0,0.05); }
.round { border-radius: 99px; min-width: 32px; min-height: 32px; padding: 0; background: rgba(255,255,255,0.14);
         border: none; box-shadow: none; color: inherit; }
.light .round { background: rgba(0,0,0,0.08); }
.round.on { background: #0a84ff; color: white; }
.title { font-weight: 600; font-size: 10pt; }
.sub { font-size: 8.5pt; opacity: 0.65; }
.small { border-radius: 14px; padding: 10px; background: rgba(255,255,255,0.08); border: none; box-shadow: none;
         color: inherit; }
.light .small { background: rgba(0,0,0,0.05); }
.small.on { background: rgba(10,132,255,0.85); color: white; }
.chev { background: transparent; border: none; box-shadow: none; color: inherit; padding: 2px 4px; opacity: 0.7; }
.row { background: transparent; border: none; box-shadow: none; color: inherit; padding: 7px 8px; border-radius: 9px; }
.row:hover { background: rgba(255,255,255,0.10); }
.light .row:hover { background: rgba(0,0,0,0.06); }
.back { background: transparent; border: none; box-shadow: none; color: #0a84ff; padding: 2px 6px; }
.link { background: transparent; border: none; box-shadow: none; color: inherit; padding: 6px 8px; opacity: 0.85; }
scale trough { min-height: 6px; border-radius: 6px; background: rgba(255,255,255,0.18); }
.light scale trough { background: rgba(0,0,0,0.12); }
scale highlight { border-radius: 6px; background: #f2f3f7; }
.light scale highlight { background: #0a84ff; }
scale slider { min-width: 16px; min-height: 16px; border-radius: 99px; background: white; border: none;
               box-shadow: 0 1px 3px rgba(0,0,0,0.4); }
"""


def run_rc(*cmd, timeout=15):
    """Run a command (never through a shell). Returns (ok, stdout, error message)."""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode == 0, r.stdout.strip(), (r.stderr or r.stdout).strip()
    except subprocess.TimeoutExpired:
        return False, "", f"{cmd[0]} took too long to answer"
    except OSError as e:
        return False, "", f"{cmd[0]} is not available ({e.strerror})"


def run(*cmd, timeout=15):
    return run_rc(*cmd, timeout=timeout)[1]


def bg(work, done=None):
    def target():
        result = work()
        if done:
            GLib.idle_add(done, result)
    threading.Thread(target=target, daemon=True).start()


def split_nmcli(line):
    """Split one line of `nmcli -t` output. nmcli escapes ':' as '\\:' and '\\' as '\\\\'."""
    fields, cur, i = [], [], 0
    while i < len(line):
        c = line[i]
        if c == "\\" and i + 1 < len(line):
            cur.append(line[i + 1])
            i += 2
            continue
        if c == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    fields.append("".join(cur))
    return fields


SAMPLE_NETWORKS = [dict(active=True, ssid="Home Wi-Fi", signal=90, secure=True, known=True),
                   dict(active=False, ssid="Office", signal=64, secure=True, known=False),
                   dict(active=False, ssid="Café Guest", signal=41, secure=False, known=False)]
SAMPLE_DEVICES = [dict(mac="00:00:00:00:00:01", name="Headphones", connected=True),
                  dict(mac="00:00:00:00:00:02", name="Keyboard", connected=False)]


# ---------- system state ----------
def wifi_state():
    on = run("nmcli", "-t", "radio", "wifi") == "enabled"
    ssid = ""
    for line in run("nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi").splitlines():
        f = split_nmcli(line)
        if len(f) >= 2 and f[0] == "yes":
            ssid = f[1]
            break
    return on, ssid


def parse_networks(out, known):
    seen, nets = set(), []
    for line in out.splitlines():
        f = split_nmcli(line)
        if len(f) < 4 or not f[1] or f[1] in seen:
            continue
        seen.add(f[1])
        nets.append(dict(active=f[0] == "*", ssid=f[1], signal=int(f[2] or 0) if f[2].isdigit() else 0,
                         secure=bool(f[3].strip()), known=f[1] in known))
    return sorted(nets, key=lambda n: (-n["active"], -n["signal"]))


def wifi_networks():
    if SAMPLE:
        return SAMPLE_NETWORKS
    out = run("nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "yes", timeout=25)
    known = {split_nmcli(l)[0] for l in run("nmcli", "-t", "-f", "NAME", "con", "show").splitlines()}
    return parse_networks(out, known)


def build_wifi_connection(ssid, password):
    """A NetworkManager profile for a WPA network. The password stays inside this object (sent over D-Bus)."""
    gi.require_version("NM", "1.0")
    from gi.repository import NM
    conn = NM.SimpleConnection.new()
    s_con = NM.SettingConnection.new()
    s_con.set_property(NM.SETTING_CONNECTION_ID, ssid)
    s_con.set_property(NM.SETTING_CONNECTION_UUID, NM.utils_uuid_generate())
    s_con.set_property(NM.SETTING_CONNECTION_TYPE, "802-11-wireless")
    s_wifi = NM.SettingWireless.new()
    s_wifi.set_property(NM.SETTING_WIRELESS_SSID, GLib.Bytes.new(ssid.encode()))
    s_wifi.set_property(NM.SETTING_WIRELESS_MODE, "infrastructure")
    s_sec = NM.SettingWirelessSecurity.new()
    s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_KEY_MGMT, "wpa-psk")
    s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_PSK, password)
    s_ip4 = NM.SettingIP4Config.new()
    s_ip4.set_property(NM.SETTING_IP_CONFIG_METHOD, "auto")
    s_ip6 = NM.SettingIP6Config.new()
    s_ip6.set_property(NM.SETTING_IP_CONFIG_METHOD, "auto")
    for setting in (s_con, s_wifi, s_sec, s_ip4, s_ip6):
        conn.add_setting(setting)
    return conn


def join_secured(ssid, password, timeout=45, client=None):
    """Join a secured network through NetworkManager's API, so the password is never on a command line.
    Returns (ok, message). A failed attempt removes the profile it created."""
    gi.require_version("NM", "1.0")
    from gi.repository import NM
    ctx = GLib.MainContext.new()
    ctx.push_thread_default()
    try:
        client = client or NM.Client.new(None)
        dev = next((d for d in client.get_devices() if d.get_device_type() == NM.DeviceType.WIFI), None)
        if dev is None:
            return False, "No Wi-Fi adapter found."
        try:
            conn = build_wifi_connection(ssid, password)
            conn.verify()
        except GLib.Error as e:
            return False, f"That password can't be used: {e.message}"
        result = {}
        loop = GLib.MainLoop.new(ctx, False)

        def added(client, res, _data=None):
            try:
                result["active"] = client.add_and_activate_connection_finish(res)
            except GLib.Error as e:
                result["error"] = e.message
            loop.quit()
        client.add_and_activate_connection_async(conn, dev, None, None, added, None)
        timer = GLib.timeout_source_new_seconds(timeout)   # on this thread's own context, not the global one
        timer.set_callback(lambda *_: loop.quit() or False)
        timer.attach(ctx)
        loop.run()
        timer.destroy()
        if "active" not in result:
            return False, result.get("error", "NetworkManager did not answer.")
        active = result["active"]
        deadline = GLib.get_monotonic_time() + timeout * 1_000_000
        while GLib.get_monotonic_time() < deadline:
            state = active.get_state()
            if state == NM.ActiveConnectionState.ACTIVATED:
                return True, f"Connected to {ssid}."
            if state in (NM.ActiveConnectionState.DEACTIVATED, NM.ActiveConnectionState.DEACTIVATING):
                break
            ctx.iteration(False)
            GLib.usleep(200_000)
        profile = active.get_connection()
        if profile is not None:
            profile.delete_async(None, None, None)
            ctx.iteration(False)
        return False, "Couldn't join. Check the password and try again."
    finally:
        ctx.pop_thread_default()


def bt_state():
    show = run("bluetoothctl", "show")
    on = "Powered: yes" in show
    names = []
    if on:
        for line in run("bluetoothctl", "devices", "Connected").splitlines():
            parts = line.split(" ", 2)
            if len(parts) == 3:
                names.append(parts[2])
    return on, names


def bt_devices():
    if SAMPLE:
        return SAMPLE_DEVICES
    connected = {l.split(" ", 2)[1] for l in run("bluetoothctl", "devices", "Connected").splitlines() if l.count(" ") >= 2}
    devs = []
    for line in run("bluetoothctl", "devices", "Paired").splitlines():
        parts = line.split(" ", 2)
        if len(parts) == 3:
            devs.append(dict(mac=parts[1], name=parts[2], connected=parts[1] in connected))
    return devs


def dnd_state():
    return run("xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb") == "true"


def dark_state():
    return "Light" not in run("xfconf-query", "-c", "xsettings", "-p", "/Net/ThemeName")


DDC_CACHE = os.path.expanduser("~/.cache/zeroai-control-center-ddc-bus")


def read_brightness(bus):
    m = re.search(r"VCP 10 C (\d+) (\d+)", run("ddcutil", "--bus", bus, "getvcp", "10", "--brief"))
    return int(m.group(1)) * 100 / max(1, int(m.group(2))) if m else None


def ddc_bus():
    """I2C bus of the external monitor. Only a working bus is cached; a failed detection is retried next time."""
    try:
        with open(DDC_CACHE) as f:
            cached = f.read().strip()
    except OSError:
        cached = ""
    if cached and read_brightness(cached) is not None:
        return cached
    m = re.search(r"/dev/i2c-(\d+)", run("ddcutil", "detect", "--brief", timeout=30))
    if not m:
        try:
            os.unlink(DDC_CACHE)
        except OSError:
            pass
        return None
    os.makedirs(os.path.dirname(DDC_CACHE), exist_ok=True)
    with open(DDC_CACHE, "w") as f:
        f.write(m.group(1))
    return m.group(1)


def brightness_state():
    bus = ddc_bus()
    value = read_brightness(bus) if bus else None
    return value, ("ddc" if value is not None else "none")


def volume_state():
    out = run("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@")
    m = re.search(r"([\d.]+)", out)
    return (float(m.group(1)) * 100 if m else 50.0), "MUTED" in out


# ---------- UI ----------
class ControlCenter(Gtk.Window):
    def __init__(self):
        super().__init__(title="Control Center")
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_keep_above(True)
        self.set_type_hint(Gdk.WindowTypeHint.UTILITY)
        screen = self.get_screen()
        visual = screen.get_rgba_visual()
        if visual:
            self.set_visual(visual)
        self.set_app_paintable(True)
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self.panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.panel.get_style_context().add_class("panel")
        self.panel.set_size_request(WIDTH, -1)
        self.add(self.panel)
        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.SLIDE_LEFT_RIGHT, transition_duration=160)
        self.stack.set_vhomogeneous(False)
        self.panel.pack_start(self.stack, True, True, 0)
        self.stack.add_named(self.build_main(), "main")
        self.wifi_page, self.wifi_list = self.build_list_page("Wi-Fi", "Network Settings…",
                                                              lambda *_: self.launch("nm-connection-editor"))
        self.bt_page, self.bt_list = self.build_list_page("Bluetooth", "Bluetooth Settings…",
                                                          lambda *_: self.launch("blueman-manager"))
        self.stack.add_named(self.wifi_page, "wifi")
        self.stack.add_named(self.bt_page, "bt")

        self.connect("key-press-event", lambda w, e: e.keyval == Gdk.KEY_Escape and self.quit())
        self.had_focus = False
        self.connect("focus-in-event", self.on_focus_in)
        self.connect("focus-out-event", self.on_focus_out)
        self.connect("realize", self.place)
        self.apply_mode(dark_state())
        self.refresh()

    # layout helpers
    def big_tile(self, icon, title, on_toggle, on_more):
        tile = Gtk.Box(spacing=10)
        tile.get_style_context().add_class("tile")
        btn = Gtk.Button()
        btn.get_style_context().add_class("round")
        btn.add(Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.BUTTON))
        btn.connect("clicked", on_toggle)
        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        t = Gtk.Label(label=title, xalign=0)
        t.get_style_context().add_class("title")
        s = Gtk.Label(label="…", xalign=0, ellipsize=3, max_width_chars=22)
        s.get_style_context().add_class("sub")
        text.pack_start(t, False, False, 0)
        text.pack_start(s, False, False, 0)
        more = Gtk.Button(label="›")
        more.get_style_context().add_class("chev")
        more.connect("clicked", on_more)
        tile.pack_start(btn, False, False, 0)
        tile.pack_start(text, True, True, 0)
        tile.pack_end(more, False, False, 0)
        return tile, btn, s

    def small_tile(self, icon, title, on_click):
        btn = Gtk.Button()
        btn.get_style_context().add_class("small")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.pack_start(Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.LARGE_TOOLBAR), False, False, 0)
        lab = Gtk.Label(label=title)
        lab.get_style_context().add_class("title")
        box.pack_start(lab, False, False, 0)
        btn.add(box)
        btn.connect("clicked", on_click)
        return btn

    def build_main(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        wifi, self.wifi_btn, self.wifi_sub = self.big_tile("network-wireless-symbolic", "Wi-Fi",
                                                            self.toggle_wifi, self.open_wifi)
        bt, self.bt_btn, self.bt_sub = self.big_tile("bluetooth-active-symbolic", "Bluetooth",
                                                      self.toggle_bt, self.open_bt)
        page.pack_start(wifi, False, False, 0)
        page.pack_start(bt, False, False, 0)

        grid = Gtk.Box(spacing=10, homogeneous=True)
        self.dnd_btn = self.small_tile("notifications-disabled-symbolic", "Do Not Disturb", self.toggle_dnd)
        self.dark_btn = self.small_tile("weather-clear-night-symbolic", "Dark Mode", self.toggle_dark)
        grid.pack_start(self.dnd_btn, True, True, 0)
        grid.pack_start(self.dark_btn, True, True, 0)
        page.pack_start(grid, False, False, 0)

        disp = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        disp.get_style_context().add_class("tile")
        dlab = Gtk.Label(label="Display", xalign=0)
        dlab.get_style_context().add_class("title")
        drow = Gtk.Box(spacing=8)
        drow.pack_start(Gtk.Image.new_from_icon_name("display-brightness-symbolic", Gtk.IconSize.BUTTON), False, False, 6)
        self.bright = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.bright.set_draw_value(False)
        self.bright.set_sensitive(False)
        self.bright_handler = self.bright.connect("value-changed", self.on_brightness)
        self.bright_timer = None
        drow.pack_start(self.bright, True, True, 0)
        disp.pack_start(dlab, False, False, 0)
        disp.pack_start(drow, False, False, 0)
        page.pack_start(disp, False, False, 0)

        sound = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        sound.get_style_context().add_class("tile")
        lab = Gtk.Label(label="Sound", xalign=0)
        lab.get_style_context().add_class("title")
        row = Gtk.Box(spacing=8)
        self.mute_btn = Gtk.Button()
        self.mute_btn.get_style_context().add_class("chev")
        self.mute_img = Gtk.Image.new_from_icon_name("audio-volume-high-symbolic", Gtk.IconSize.BUTTON)
        self.mute_btn.add(self.mute_img)
        self.mute_btn.connect("clicked", self.toggle_mute)
        self.vol = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.vol.set_draw_value(False)
        self.vol_handler = self.vol.connect("value-changed", self.set_volume)
        row.pack_start(self.mute_btn, False, False, 0)
        row.pack_start(self.vol, True, True, 0)
        sound.pack_start(lab, False, False, 0)
        sound.pack_start(row, False, False, 0)
        page.pack_start(sound, False, False, 0)

        settings = Gtk.Button(label="Settings…", xalign=0)
        settings.get_style_context().add_class("link")
        settings.connect("clicked", lambda *_: self.launch("xfce4-settings-manager"))
        page.pack_start(settings, False, False, 0)
        return page

    def build_list_page(self, title, settings_label, settings_cb):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        head = Gtk.Box(spacing=6)
        back = Gtk.Button(label="‹ Back")
        back.get_style_context().add_class("back")
        back.connect("clicked", lambda *_: self.show_main())
        t = Gtk.Label(label=title, xalign=0)
        t.get_style_context().add_class("title")
        head.pack_start(back, False, False, 0)
        head.pack_start(t, True, True, 0)
        page.pack_start(head, False, False, 0)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        scroller = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
        scroller.set_propagate_natural_height(True)
        scroller.set_max_content_height(320)
        scroller.add(box)
        page.pack_start(scroller, True, True, 0)
        link = Gtk.Button(label=settings_label, xalign=0)
        link.get_style_context().add_class("link")
        link.connect("clicked", settings_cb)
        page.pack_start(link, False, False, 0)
        return page, box

    def set_on(self, widget, on):
        ctx = widget.get_style_context()
        (ctx.add_class if on else ctx.remove_class)("on")

    # state
    def refresh(self):
        bg(lambda: (wifi_state(), bt_state(), dnd_state(), dark_state(), volume_state()), self.show_state)
        bg(brightness_state, self.show_brightness)

    def show_brightness(self, state):
        value, _how = state
        if SAMPLE:
            value = 70
        if value is not None:
            self.bright.handler_block(self.bright_handler)
            self.bright.set_value(value)
            self.bright.handler_unblock(self.bright_handler)
            self.bright.set_sensitive(True)
        return False

    def on_brightness(self, scale):
        if SAMPLE:
            return
        # monitors answer slowly over DDC/CI: send only the last value after a short pause
        if self.bright_timer:
            GLib.source_remove(self.bright_timer)
        self.bright_timer = GLib.timeout_add(250, self.send_brightness)

    def send_brightness(self):
        self.bright_timer = None
        v, bus = int(self.bright.get_value()), ddc_bus()
        if bus:
            bg(lambda: run("ddcutil", "--bus", bus, "--noverify", "setvcp", "10", str(v)))
        return False

    def show_state(self, state):
        (won, ssid), (bon, names), dnd, dark, (vol, muted) = state
        if SAMPLE:
            won, ssid, bon, names = True, "Home Wi-Fi", True, ["Headphones"]
        self.set_on(self.wifi_btn, won)
        self.wifi_sub.set_text(ssid or ("Not connected" if won else "Off"))
        self.set_on(self.bt_btn, bon)
        self.bt_sub.set_text(", ".join(names) if names else ("On" if bon else "Off"))
        self.set_on(self.dnd_btn, dnd)
        self.set_on(self.dark_btn, dark)
        self.vol.handler_block(self.vol_handler)
        self.vol.set_value(vol)
        self.vol.handler_unblock(self.vol_handler)
        self.mute_img.set_from_icon_name("audio-volume-muted-symbolic" if muted else
                                         "audio-volume-high-symbolic", Gtk.IconSize.BUTTON)
        return False

    # actions
    def toggle_wifi(self, *_):
        if SAMPLE:
            return
        on = "on" in self.wifi_btn.get_style_context().list_classes()
        bg(lambda: run("nmcli", "radio", "wifi", "off" if on else "on"), lambda _: self.refresh())

    def toggle_bt(self, *_):
        if SAMPLE:
            return
        on = "on" in self.bt_btn.get_style_context().list_classes()
        def work():
            if not on:
                run("rfkill", "unblock", "bluetooth")
            run("bluetoothctl", "power", "off" if on else "on")
        bg(work, lambda _: self.refresh())

    def toggle_dnd(self, *_):
        if SAMPLE:
            return
        new = "false" if dnd_state() else "true"
        run("xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb", "-n", "-t", "bool", "-s", new) or \
            run("xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb", "-s", new)
        self.refresh()

    def toggle_dark(self, *_):
        if SAMPLE:
            return
        mode = LIGHT if dark_state() else DARK
        run("xfconf-query", "-c", "xsettings", "-p", "/Net/ThemeName", "-s", mode["gtk"])
        run("xfconf-query", "-c", "xsettings", "-p", "/Net/IconThemeName", "-s", mode["icons"])
        run("xfconf-query", "-c", "xfwm4", "-p", "/general/theme", "-s", mode["wm"])
        self.apply_mode(mode is DARK)
        self.refresh()

    def apply_mode(self, dark):
        ctx = self.panel.get_style_context()
        (ctx.remove_class if dark else ctx.add_class)("light")

    def set_volume(self, scale):
        if SAMPLE:
            return
        v = int(scale.get_value())
        bg(lambda: run("wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{v}%"))

    def toggle_mute(self, *_):
        if SAMPLE:
            return
        bg(lambda: run("wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"), lambda _: self.refresh())

    def show_main(self):
        self.stack.set_visible_child_name("main")
        self.refresh()

    def clear(self, box, message):
        for child in box.get_children():
            box.remove(child)
        lab = Gtk.Label(label=message, xalign=0)
        lab.get_style_context().add_class("sub")
        box.pack_start(lab, False, False, 4)
        box.show_all()

    def open_wifi(self, *_):
        self.stack.set_visible_child_name("wifi")
        self.clear(self.wifi_list, "Looking for networks…")
        bg(wifi_networks, self.fill_wifi)

    def fill_wifi(self, nets):
        for child in self.wifi_list.get_children():
            self.wifi_list.remove(child)
        if not nets:
            self.clear(self.wifi_list, "No networks found")
            return False
        for n in nets:
            btn = Gtk.Button()
            btn.get_style_context().add_class("row")
            row = Gtk.Box(spacing=8)
            bars = "▂▄▆█"[: max(1, min(4, n["signal"] // 25 + 1))]
            name = Gtk.Label(label=("✓ " if n["active"] else "") + n["ssid"], xalign=0, ellipsize=3)
            row.pack_start(name, True, True, 0)
            meta = Gtk.Label(label=("🔒 " if n["secure"] else "") + bars)
            meta.get_style_context().add_class("sub")
            row.pack_end(meta, False, False, 0)
            btn.add(row)
            btn.connect("clicked", self.join_wifi, n)
            self.wifi_list.pack_start(btn, False, False, 0)
        self.wifi_list.show_all()
        return False

    def join_wifi(self, _btn, net):
        if net["active"] or SAMPLE:
            return
        if net["known"] or not net["secure"]:
            self.clear(self.wifi_list, f"Joining {net['ssid']}…")
            cmd = ("nmcli", "con", "up", "id", net["ssid"]) if net["known"] else ("nmcli", "dev", "wifi", "connect", net["ssid"])
            bg(lambda: run_rc(*cmd, timeout=40)[::2], lambda r: self.join_done(net, r))
            return
        self.ask_password(net)

    def ask_password(self, net, error=None):
        ssid = net["ssid"]
        for child in self.wifi_list.get_children():
            self.wifi_list.remove(child)
        lab = Gtk.Label(label=f"Password for {ssid}", xalign=0)
        lab.get_style_context().add_class("title")
        widgets = [lab]
        if error:
            err = Gtk.Label(label=error, xalign=0, wrap=True)
            err.get_style_context().add_class("sub")
            widgets.append(err)
        entry = Gtk.Entry(visibility=False, activates_default=True)
        join = Gtk.Button(label="Join")
        join.get_style_context().add_class("small")
        def go(*_):
            pw = entry.get_text()
            if len(pw) < 8:
                self.ask_password(net, "Wi-Fi passwords have at least 8 characters.")
                return
            self.clear(self.wifi_list, f"Joining {ssid}…")
            bg(lambda: join_secured(ssid, pw), lambda r: self.join_done(net, r, asked=True))
        join.connect("clicked", go)
        entry.connect("activate", go)
        for w in widgets + [entry, join]:
            self.wifi_list.pack_start(w, False, False, 4)
        self.wifi_list.show_all()
        entry.grab_focus()

    def join_done(self, net, result, asked=False):
        ok, message = result
        if ok:
            self.show_main()
        elif asked or (net["secure"] and not net["known"]):
            self.ask_password(net, message or "Couldn't join. Check the password and try again.")
        else:
            self.show_error(self.wifi_list, f"Couldn't join {net['ssid']}: {message or 'no answer'}", self.open_wifi)
        return False

    def show_error(self, box, message, retry):
        self.clear(box, message)
        again = Gtk.Button(label="Try again")
        again.get_style_context().add_class("small")
        again.connect("clicked", lambda *_: retry())
        box.pack_start(again, False, False, 4)
        box.show_all()

    def open_bt(self, *_):
        self.stack.set_visible_child_name("bt")
        self.clear(self.bt_list, "Loading devices…")
        bg(bt_devices, self.fill_bt)

    def fill_bt(self, devs):
        for child in self.bt_list.get_children():
            self.bt_list.remove(child)
        if not devs:
            self.clear(self.bt_list, "No paired devices yet. Pair one in Bluetooth Settings.")
            return False
        for d in devs:
            btn = Gtk.Button()
            btn.get_style_context().add_class("row")
            row = Gtk.Box(spacing=8)
            row.pack_start(Gtk.Label(label=d["name"], xalign=0, ellipsize=3), True, True, 0)
            st = Gtk.Label(label="Connected" if d["connected"] else "Not connected")
            st.get_style_context().add_class("sub")
            row.pack_end(st, False, False, 0)
            btn.add(row)
            btn.connect("clicked", self.toggle_device, d)
            self.bt_list.pack_start(btn, False, False, 0)
        self.bt_list.show_all()
        return False

    def toggle_device(self, _btn, dev):
        if SAMPLE:
            return
        self.clear(self.bt_list, ("Disconnecting " if dev["connected"] else "Connecting ") + dev["name"] + "…")
        action = "disconnect" if dev["connected"] else "connect"
        def done(r):
            ok, _out, err = r
            if ok:
                self.open_bt()
            else:
                self.show_error(self.bt_list, f"Couldn't {action} {dev['name']}: {err or 'no answer'}", self.open_bt)
            return False
        bg(lambda: run_rc("bluetoothctl", action, dev["mac"], timeout=30), done)

    def launch(self, cmd):
        subprocess.Popen([cmd], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.quit()

    # window behaviour
    def place(self, *_):
        display = Gdk.Display.get_default()
        mon = display.get_primary_monitor() or display.get_monitor(0)
        geo = mon.get_geometry()
        self.move(geo.x + geo.width - WIDTH - 24 - 10, geo.y + 36)

    def on_focus_in(self, *_):
        self.had_focus = True
        return False

    def on_focus_out(self, *_):
        # close like the macOS panel when you click elsewhere (only after it was actually focused)
        if self.had_focus:
            GLib.timeout_add(150, lambda: (not self.is_active()) and self.quit())
        return False

    def quit(self, *_):
        try:
            os.unlink(PIDFILE)
        except OSError:
            pass
        Gtk.main_quit()
        return False


def main():
    # second launch closes the open panel (click the icon again to dismiss)
    try:
        pid = int(open(PIDFILE).read())
        os.kill(pid, signal.SIGTERM)
        os.unlink(PIDFILE)
        return
    except (OSError, ValueError):
        pass
    with open(PIDFILE, "w") as f:
        f.write(str(os.getpid()))
    win = ControlCenter()
    signal.signal(signal.SIGTERM, lambda *_: win.quit())
    try:
        gi.require_version("GLibUnix", "2.0")
        from gi.repository import GLibUnix
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, win.quit)
    except (ValueError, ImportError, AttributeError):  # older GLib (Ubuntu 24.04) has it in GLib itself
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, win.quit)
    win.show_all()
    win.present()
    Gtk.main()


if __name__ == "__main__":
    main()
