#!/usr/bin/env python3
"""
StreamTap BLE HID Mouse Auto-Clicker for iOS (works in the REAL TikTok app!)

Emulates a standard Bluetooth Low Energy HID Mouse (HOGP, UUID 0x1812) via BlueZ D-Bus.
Pair your iPhone to "StreamTap Mouse" in Settings > Bluetooth, aim the pointer inside
the real TikTok app, and click Start / Turbo to send real hardware clicks at high speed.
"""

import os
import time
import threading

import dbus
import dbus.exceptions
import dbus.mainloop.glib
import dbus.service
import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk

BLUEZ_SERVICE_NAME = "org.bluez"
GATT_MANAGER_IFACE = "org.bluez.GattManager1"
LE_ADVERTISING_MANAGER_IFACE = "org.bluez.LEAdvertisingManager1"
DBUS_OM_IFACE = "org.freedesktop.DBus.ObjectManager"
DBUS_PROP_IFACE = "org.freedesktop.DBus.Properties"
GATT_SERVICE_IFACE = "org.bluez.GattService1"
GATT_CHRC_IFACE = "org.bluez.GattCharacteristic1"
GATT_DESC_IFACE = "org.bluez.GattDescriptor1"
LE_ADVERTISEMENT_IFACE = "org.bluez.LEAdvertisement1"

# Apple-spec 4-byte HID Mouse Report Descriptor (Report ID 1: Buttons, X, Y, Wheel)
HID_REPORT_MAP = [
    0x05, 0x01,  # Usage Page (Generic Desktop)
    0x09, 0x02,  # Usage (Mouse)
    0xA1, 0x01,  # Collection (Application)
    0x85, 0x01,  #   Report ID (1)
    0x09, 0x01,  #   Usage (Pointer)
    0xA1, 0x00,  #   Collection (Physical)
    0x05, 0x09,  #     Usage Page (Buttons)
    0x19, 0x01,  #     Usage Minimum (1)
    0x29, 0x03,  #     Usage Maximum (3)
    0x15, 0x00,  #     Logical Minimum (0)
    0x25, 0x01,  #     Logical Maximum (1)
    0x95, 0x03,  #     Report Count (3)
    0x75, 0x01,  #     Report Size (1)
    0x81, 0x02,  #     Input (Data, Variable, Absolute)
    0x95, 0x01,  #     Report Count (1)
    0x75, 0x05,  #     Report Size (5)
    0x81, 0x03,  #     Input (Constant)
    0x05, 0x01,  #     Usage Page (Generic Desktop)
    0x09, 0x30,  #     Usage (X)
    0x09, 0x31,  #     Usage (Y)
    0x09, 0x38,  #     Usage (Wheel)
    0x15, 0x81,  #     Logical Minimum (-127)
    0x25, 0x7F,  #     Logical Maximum (127)
    0x75, 0x08,  #     Report Size (8)
    0x95, 0x03,  #     Report Count (3)
    0x81, 0x06,  #     Input (Data, Variable, Relative)
    0xC0,        #   End Collection
    0xC0,        # End Collection
]


AGENT_IFACE = "org.bluez.Agent1"
AGENT_MANAGER_IFACE = "org.bluez.AgentManager1"


class AutoPairAgent(dbus.service.Object):
    PATH = "/org/streamtap/agent"

    def __init__(self, bus):
        super().__init__(bus, self.PATH)

    @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
    def Release(self):
        pass

    @dbus.service.method(AGENT_IFACE, in_signature="os", out_signature="")
    def AuthorizeService(self, device, uuid):
        print(f"Auto-authorized service {uuid} for {device}", flush=True)

    @dbus.service.method(AGENT_IFACE, in_signature="ou", out_signature="")
    def RequestConfirmation(self, device, passkey):
        print(f"Auto-confirmed pairing for {device} (passkey {passkey:06d})", flush=True)

    @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="")
    def RequestAuthorization(self, device):
        print(f"Auto-authorized device {device}", flush=True)

    @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
    def Cancel(self):
        pass


class Advertisement(dbus.service.Object):
    PATH_BASE = "/org/streamtap/advertisement"

    def __init__(self, bus, index):
        self.path = f"{self.PATH_BASE}{index}"
        self.bus = bus
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            LE_ADVERTISEMENT_IFACE: {
                "Type": "peripheral",
                "LocalName": dbus.String("StreamTap"),
                "ServiceUUIDs": dbus.Array(["1812"], signature="s"),
                "Appearance": dbus.UInt16(0x03C2),  # HID Mouse
                "Discoverable": dbus.Boolean(True),
            }
        }

    def get_path(self):
        return dbus.ObjectPath(self.path)

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface != LE_ADVERTISEMENT_IFACE:
            raise dbus.exceptions.DBusException("org.freedesktop.DBus.Error.InvalidArgs")
        return self.get_properties()[LE_ADVERTISEMENT_IFACE]

    @dbus.service.method(LE_ADVERTISEMENT_IFACE, in_signature="", out_signature="")
    def Release(self):
        print("BLE Advertisement released", flush=True)


class Application(dbus.service.Object):
    def __init__(self, bus):
        self.path = "/org/streamtap/app"
        self.services = []
        super().__init__(bus, self.path)

    def get_path(self):
        return dbus.ObjectPath(self.path)

    def add_service(self, service):
        self.services.append(service)

    @dbus.service.method(DBUS_OM_IFACE, out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        response = {}
        for service in self.services:
            response[service.get_path()] = service.get_properties()
            for chrc in service.characteristics:
                response[chrc.get_path()] = chrc.get_properties()
                for desc in chrc.descriptors:
                    response[desc.get_path()] = desc.get_properties()
        return response


class Service(dbus.service.Object):
    def __init__(self, bus, index, uuid, primary=True):
        self.path = f"/org/streamtap/app/service{index}"
        self.bus = bus
        self.uuid = uuid
        self.primary = primary
        self.characteristics = []
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            GATT_SERVICE_IFACE: {
                "UUID": self.uuid,
                "Primary": self.primary,
                "Characteristics": dbus.Array(
                    [c.get_path() for c in self.characteristics], signature="o"
                ),
            }
        }

    def get_path(self):
        return dbus.ObjectPath(self.path)

    def add_characteristic(self, chrc):
        self.characteristics.append(chrc)

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties()[GATT_SERVICE_IFACE]


class Characteristic(dbus.service.Object):
    def __init__(self, bus, index, uuid, flags, service, value=None):
        self.path = f"{service.path}/char{index}"
        self.bus = bus
        self.uuid = uuid
        self.service = service
        self.flags = flags
        self.descriptors = []
        self.value = [dbus.Byte(b) for b in (value or [0])]
        self.notifying = False
        self.on_notify_change = None
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            GATT_CHRC_IFACE: {
                "Service": self.service.get_path(),
                "UUID": self.uuid,
                "Flags": self.flags,
                "Descriptors": dbus.Array(
                    [d.get_path() for d in self.descriptors], signature="o"
                ),
            }
        }

    def get_path(self):
        return dbus.ObjectPath(self.path)

    def add_descriptor(self, desc):
        self.descriptors.append(desc)

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties()[GATT_CHRC_IFACE]

    @dbus.service.method(GATT_CHRC_IFACE, in_signature="a{sv}", out_signature="ay")
    def ReadValue(self, options):
        print(f"iPhone read {self.uuid} ({len(self.value)} bytes)", flush=True)
        return dbus.Array(self.value, signature="y")

    @dbus.service.method(GATT_CHRC_IFACE, in_signature="aya{sv}")
    def WriteValue(self, value, options):
        self.value = list(value)
        print(f"iPhone wrote {self.uuid}: {[int(b) for b in self.value]}", flush=True)

    @dbus.service.method(GATT_CHRC_IFACE)
    def StartNotify(self):
        self.notifying = True
        print(f"iPhone subscribed to {self.uuid}!", flush=True)
        if self.on_notify_change:
            self.on_notify_change(True)

    @dbus.service.method(GATT_CHRC_IFACE)
    def StopNotify(self):
        self.notifying = False
        print(f"iPhone unsubscribed from {self.uuid}", flush=True)
        if self.on_notify_change:
            self.on_notify_change(False)

    @dbus.service.signal(DBUS_PROP_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    def send_report(self, report_bytes):
        self.value = [dbus.Byte(b & 0xFF) for b in report_bytes]
        if self.notifying:
            self.PropertiesChanged(
                GATT_CHRC_IFACE,
                {"Value": dbus.Array(self.value, signature="y")},
                [],
            )
        return False


class Descriptor(dbus.service.Object):
    def __init__(self, bus, index, uuid, flags, chrc, value):
        self.path = f"{chrc.path}/desc{index}"
        self.bus = bus
        self.uuid = uuid
        self.flags = flags
        self.chrc = chrc
        self.value = [dbus.Byte(b) for b in value]
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            GATT_DESC_IFACE: {
                "Characteristic": self.chrc.get_path(),
                "UUID": self.uuid,
                "Flags": self.flags,
            }
        }

    def get_path(self):
        return dbus.ObjectPath(self.path)

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties()[GATT_DESC_IFACE]

    @dbus.service.method(GATT_DESC_IFACE, in_signature="a{sv}", out_signature="ay")
    def ReadValue(self, options):
        print(f"iPhone read descriptor {self.uuid}: {[int(b) for b in self.value]}", flush=True)
        return dbus.Array(self.value, signature="y")


class BLEMouseServer:
    def __init__(self, on_status_change=None):
        self.on_status_change = on_status_change
        self.connected = False
        self.running_clicker = False
        self.cps = 35
        self.click_count = 0

        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        self.bus = dbus.SystemBus()
        self.adapter_path = self._find_adapter()
        if not self.adapter_path:
            raise RuntimeError("No Bluetooth adapter with GattManager1 + LEAdvertisingManager1 found")

        adapter_props = dbus.Interface(
            self.bus.get_object(BLUEZ_SERVICE_NAME, self.adapter_path), DBUS_PROP_IFACE
        )
        adapter_props.Set("org.bluez.Adapter1", "Powered", dbus.Boolean(True))
        adapter_props.Set("org.bluez.Adapter1", "Alias", dbus.String("StreamTap"))
        adapter_props.Set("org.bluez.Adapter1", "DiscoverableTimeout", dbus.UInt32(0))
        adapter_props.Set("org.bluez.Adapter1", "PairableTimeout", dbus.UInt32(0))
        adapter_props.Set("org.bluez.Adapter1", "Pairable", dbus.Boolean(True))
        adapter_props.Set("org.bluez.Adapter1", "Discoverable", dbus.Boolean(True))

        self.app = Application(self.bus)

        # 1. HID Service (0x1812)
        hid = Service(self.bus, 0, "1812", True)
        hid.add_characteristic(Characteristic(self.bus, 0, "2A4A", ["read"], hid, [0x11, 0x01, 0x00, 0x03]))
        hid.add_characteristic(Characteristic(self.bus, 1, "2A4B", ["read"], hid, HID_REPORT_MAP))
        hid.add_characteristic(Characteristic(self.bus, 2, "2A4C", ["write-without-response"], hid, [0x00]))
        hid.add_characteristic(Characteristic(self.bus, 3, "2A4E", ["read", "write-without-response"], hid, [0x01]))
        self.report_chrc = Characteristic(
            self.bus, 4, "2A4D", ["read", "notify"], hid, [0x00, 0x00, 0x00, 0x00]
        )
        self.report_chrc.add_descriptor(
            Descriptor(self.bus, 0, "2908", ["read"], self.report_chrc, [0x01, 0x01])
        )
        self.report_chrc.on_notify_change = self._on_notify_change
        hid.add_characteristic(self.report_chrc)
        # Boot Mouse Input Report (0x2A33)
        self.boot_chrc = Characteristic(
            self.bus, 5, "2A33", ["read", "notify"], hid, [0x00, 0x00, 0x00]
        )
        hid.add_characteristic(self.boot_chrc)
        self.app.add_service(hid)

        # 2. Battery Service (0x180F)
        bat = Service(self.bus, 1, "180F", True)
        bat.add_characteristic(Characteristic(self.bus, 0, "2A19", ["read", "notify"], bat, [100]))
        self.app.add_service(bat)

        # 3. Device Information Service (0x180A)
        dis = Service(self.bus, 2, "180A", True)
        dis.add_characteristic(
            Characteristic(self.bus, 0, "2A50", ["read"], dis, [0x02, 0x0A, 0x00, 0x01, 0x00, 0x01, 0x00])
        )
        self.app.add_service(dis)

        self.adv = Advertisement(self.bus, 0)
        self.agent = AutoPairAgent(self.bus)

    def _find_adapter(self):
        om = dbus.Interface(self.bus.get_object(BLUEZ_SERVICE_NAME, "/"), DBUS_OM_IFACE)
        for path, ifaces in om.GetManagedObjects().items():
            if GATT_MANAGER_IFACE in ifaces and LE_ADVERTISING_MANAGER_IFACE in ifaces:
                return path
        return None

    def _on_notify_change(self, connected):
        self.connected = connected
        if connected:
            # Send a gentle visible wiggle so iOS immediately reveals the pointer
            def _wake_cursor():
                time.sleep(0.4)
                for dx, dy in [(25, 0), (0, 25), (-25, 0), (0, -25)]:
                    self.move(dx, dy)
                    time.sleep(0.06)
                print("Sent wake-cursor wiggle to iPhone!", flush=True)
            threading.Thread(target=_wake_cursor, daemon=True).start()
        if self.on_status_change:
            GLib.idle_add(self.on_status_change, connected)

    def register(self):
        try:
            agent_mgr = dbus.Interface(
                self.bus.get_object(BLUEZ_SERVICE_NAME, "/org/bluez"), AGENT_MANAGER_IFACE
            )
            agent_mgr.RegisterAgent(self.agent.PATH, "NoInputNoOutput")
            agent_mgr.RequestDefaultAgent(self.agent.PATH)
            print("Auto-pair Bluetooth agent registered!", flush=True)
        except Exception as e:
            print(f"Agent note (desktop agent already active): {e}", flush=True)

        gatt_mgr = dbus.Interface(
            self.bus.get_object(BLUEZ_SERVICE_NAME, self.adapter_path), GATT_MANAGER_IFACE
        )
        adv_mgr = dbus.Interface(
            self.bus.get_object(BLUEZ_SERVICE_NAME, self.adapter_path), LE_ADVERTISING_MANAGER_IFACE
        )
        gatt_mgr.RegisterApplication(
            self.app.get_path(),
            {},
            reply_handler=lambda: print("GATT HID Mouse registered!", flush=True),
            error_handler=lambda e: print(f"GATT register error: {e}", flush=True),
        )
        adv_mgr.RegisterAdvertisement(
            self.adv.get_path(),
            {},
            reply_handler=lambda: print("Advertising as 'StreamTap Mouse'!", flush=True),
            error_handler=lambda e: print(f"Advertisement error: {e}", flush=True),
        )
        threading.Thread(target=self._click_loop, daemon=True).start()

    def move(self, dx, dy):
        dx = max(-127, min(127, int(dx))) & 0xFF
        dy = max(-127, min(127, int(dy))) & 0xFF
        GLib.idle_add(self.report_chrc.send_report, [0x00, dx, dy, 0x00])
        GLib.idle_add(self.boot_chrc.send_report, [0x00, dx, dy])

    def auto_center(self, on_done=None):
        """Sweeps cursor to top-left (0,0) then moves directly to screen center."""
        def _seq():
            for _ in range(10):
                self.move(-120, -120)
                time.sleep(0.015)
            for _ in range(4):
                self.move(52, 95)
                time.sleep(0.015)
            if on_done:
                GLib.idle_add(on_done)
        threading.Thread(target=_seq, daemon=True).start()

    def single_click(self):
        def _tap():
            GLib.idle_add(self.report_chrc.send_report, [0x01, 0x00, 0x00, 0x00])
            GLib.idle_add(self.boot_chrc.send_report, [0x01, 0x00, 0x00])
            time.sleep(0.015)
            GLib.idle_add(self.report_chrc.send_report, [0x00, 0x00, 0x00, 0x00])
            GLib.idle_add(self.boot_chrc.send_report, [0x00, 0x00, 0x00])
            self.click_count += 1
        threading.Thread(target=_tap, daemon=True).start()

    def _click_loop(self):
        jiggle_dir = 1
        while True:
            if self.running_clicker and self.connected:
                # iOS BLE HID connection interval is ~15ms; keep down & up >= 22ms each
                # so BlueZ never coalesces DOWN+UP into the same BLE frame.
                interval = max(0.044, 1.0 / max(1, self.cps))
                hold = max(0.022, min(0.030, interval * 0.45))
                dx = 0
                if self.click_count > 0 and self.click_count % 20 == 0:
                    dx = jiggle_dir & 0xFF
                    jiggle_dir = -jiggle_dir
                GLib.idle_add(self.report_chrc.send_report, [0x01, dx, 0x00, 0x00])
                GLib.idle_add(self.boot_chrc.send_report, [0x01, dx, 0x00])
                time.sleep(hold)
                GLib.idle_add(self.report_chrc.send_report, [0x00, 0x00, 0x00, 0x00])
                GLib.idle_add(self.boot_chrc.send_report, [0x00, 0x00, 0x00])
                self.click_count += 1
                time.sleep(max(0.022, interval - hold))
            else:
                time.sleep(0.05)


class StreamTapWindow(Gtk.Window):
    def __init__(self, server: BLEMouseServer):
        super().__init__(title="StreamTap BLE Mouse — Real TikTok Auto-Clicker")
        self.server = server
        self.set_default_size(400, 500)
        self.set_resizable(False)
        self.set_border_width(16)

        css = b"""
        window { background-color: #0D0F17; color: #FFFFFF; }
        label { color: #E8ECF4; }
        .title { font-size: 18px; font-weight: 800; color: #FFFFFF; }
        .subtitle { font-size: 11px; color: #8B94A8; }
        .status-wait { background: #181D2B; color: #FFB020; border-radius: 10px; padding: 10px; font-weight: 700; }
        .status-ok { background: #112A22; color: #2CE684; border-radius: 10px; padding: 10px; font-weight: 700; }
        .counter { font-family: monospace; font-size: 22px; font-weight: 800; color: #FFFFFF; }
        .auto-btn { background: #FF8A00; color: #0B0D14; font-size: 13px; font-weight: 900; border-radius: 10px; padding: 10px; border: none; }
        .start-btn { background: #19C37D; color: #FFFFFF; font-size: 14px; font-weight: 800; border-radius: 10px; padding: 10px; border: none; }
        .stop-btn { background: #FF335C; color: #FFFFFF; font-size: 14px; font-weight: 800; border-radius: 10px; padding: 10px; border: none; }
        .dpad-btn { background: #1E2436; color: #FFFFFF; font-weight: 700; border-radius: 8px; padding: 8px; border: none; }
        .tap-btn { background: #FF335C; color: #FFFFFF; font-weight: 800; border-radius: 8px; padding: 8px; border: none; }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        vbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.add(vbox)

        title = Gtk.Label(label="StreamTap BLE Mouse")
        title.get_style_context().add_class("title")
        vbox.pack_start(title, False, False, 0)

        sub = Gtk.Label(label="Real Hardware Clicks Inside the Official TikTok App")
        sub.get_style_context().add_class("subtitle")
        vbox.pack_start(sub, False, False, 0)

        self.status_lbl = Gtk.Label(
            label="1. On iPhone: Settings → Bluetooth → Tap 'StreamTap Mouse'\n2. Open TikTok, aim cursor below, & click START"
        )
        self.status_lbl.set_line_wrap(True)
        self.status_lbl.get_style_context().add_class("status-wait")
        vbox.pack_start(self.status_lbl, False, False, 0)

        self.count_lbl = Gtk.Label(label="0 clicks")
        self.count_lbl.get_style_context().add_class("counter")
        vbox.pack_start(self.count_lbl, False, False, 0)

        self.auto_btn = Gtk.Button(label="⚡  AUTO-AIM CENTER & START TURBO")
        self.auto_btn.get_style_context().add_class("auto-btn")
        self.auto_btn.connect("clicked", self.on_auto_turbo)
        vbox.pack_start(self.auto_btn, False, False, 0)

        self.start_btn = Gtk.Button(label="▶  START AUTO-CLICKER  (Space)")
        self.start_btn.get_style_context().add_class("start-btn")
        self.start_btn.connect("clicked", self.on_toggle)
        vbox.pack_start(self.start_btn, False, False, 0)

        self.spd_lbl = Gtk.Label(label="Speed: 20 CPS (BLE Max)")
        vbox.pack_start(self.spd_lbl, False, False, 0)

        adj = Gtk.Adjustment(value=20, lower=2, upper=22, step_increment=1, page_increment=2)
        scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL, adjustment=adj)
        scale.set_draw_value(False)
        scale.connect("value-changed", self.on_speed_change)
        vbox.pack_start(scale, False, False, 0)

        aim_lbl = Gtk.Label(label="Aim iPhone Pointer (or use Arrow Keys):")
        aim_lbl.get_style_context().add_class("subtitle")
        vbox.pack_start(aim_lbl, False, False, 0)

        grid = Gtk.Grid(column_spacing=6, row_spacing=6, halign=Gtk.Align.CENTER)
        b_up = self._mk_btn("▲", "dpad-btn", lambda _: self.server.move(0, -35))
        b_dn = self._mk_btn("▼", "dpad-btn", lambda _: self.server.move(0, 35))
        b_lt = self._mk_btn("◀", "dpad-btn", lambda _: self.server.move(-35, 0))
        b_rt = self._mk_btn("▶", "dpad-btn", lambda _: self.server.move(35, 0))
        b_tp = self._mk_btn("TAP", "tap-btn", lambda _: self.server.single_click())
        grid.attach(b_up, 1, 0, 1, 1)
        grid.attach(b_lt, 0, 1, 1, 1)
        grid.attach(b_tp, 1, 1, 1, 1)
        grid.attach(b_rt, 2, 1, 1, 1)
        grid.attach(b_dn, 1, 2, 1, 1)
        vbox.pack_start(grid, False, False, 0)

        self.connect("key-press-event", self.on_key_press)
        self.connect("destroy", Gtk.main_quit)
        self.server.on_status_change = self.on_connection_change
        GLib.timeout_add(120, self.refresh_counter)

    def _mk_btn(self, text, css_cls, cb):
        b = Gtk.Button(label=text)
        b.set_size_request(58, 36)
        b.get_style_context().add_class(css_cls)
        b.connect("clicked", cb)
        return b

    def on_connection_change(self, connected):
        ctx = self.status_lbl.get_style_context()
        if connected:
            ctx.remove_class("status-wait")
            ctx.add_class("status-ok")
            self.status_lbl.set_text("Connected to iPhone! Aim pointer in TikTok & hit START")
        else:
            ctx.remove_class("status-ok")
            ctx.add_class("status-wait")
            self.status_lbl.set_text("Waiting for iPhone → Settings → Bluetooth → 'StreamTap Mouse'")
        return False

    def on_auto_turbo(self, _widget=None):
        def _after_center():
            if not self.server.running_clicker:
                self.on_toggle()
            return False
        self.server.auto_center(on_done=_after_center)

    def on_toggle(self, _widget=None):
        self.server.running_clicker = not self.server.running_clicker
        ctx = self.start_btn.get_style_context()
        if self.server.running_clicker:
            ctx.remove_class("start-btn")
            ctx.add_class("stop-btn")
            self.start_btn.set_label("■  STOP AUTO-CLICKER  (Space)")
        else:
            ctx.remove_class("stop-btn")
            ctx.add_class("start-btn")
            self.start_btn.set_label("▶  START AUTO-CLICKER  (Space)")

    def on_speed_change(self, scale):
        v = int(scale.get_value())
        self.server.cps = v
        tag = "⚡ BLE MAX" if v >= 18 else ("Fast" if v >= 10 else "Human")
        self.spd_lbl.set_text(f"Speed: {v} CPS ({tag})")

    def on_key_press(self, _widget, event):
        key = Gdk.keyval_name(event.keyval)
        if key == "Up":
            self.server.move(0, -35)
            return True
        if key == "Down":
            self.server.move(0, 35)
            return True
        if key == "Left":
            self.server.move(-35, 0)
            return True
        if key == "Right":
            self.server.move(35, 0)
            return True
        if key == "space":
            self.on_toggle()
            return True
        return False

    def refresh_counter(self):
        self.count_lbl.set_text(f"{self.server.click_count:,} clicks")
        return True


if __name__ == "__main__":
    server = BLEMouseServer()
    server.register()
    if os.environ.get("DISPLAY"):
        win = StreamTapWindow(server)
        win.show_all()
        Gtk.main()
    else:
        print("Running headless. Press Ctrl+C to stop.", flush=True)
        GLib.MainLoop().run()
