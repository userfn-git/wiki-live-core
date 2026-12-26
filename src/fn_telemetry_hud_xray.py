import ctypes
from ctypes import wintypes
import hashlib
import json
import os
import sys
import threading
import time
import tkinter as tk

# Win32 Constants
GWL_EXSTYLE = -20
WS_EX_LAYERED = 0x00080000
WS_EX_TRANSPARENT = 0x00000020
WS_EX_TOOLWINDOW = 0x00000080
WS_EX_NOACTIVATE = 0x08000000

WM_INPUT = 0x00FF
RIDEV_INPUTSINK = 0x00000100
HWND_MESSAGE = wintypes.HWND(-3)

# Virtual Key Codes (FNPRO KBM Layout)
VK_W, VK_A, VK_S, VK_D = 0x57, 0x41, 0x53, 0x44
VK_Q, VK_E = 0x51, 0x45
VK_1, VK_2 = 0x31, 0x32
VK_LBUTTON, VK_RBUTTON = 0x01, 0x02

LOCK_FILE = r"C:\Dev\core\terminals\config\curve_guard\baseline_lock.json"
DODGE_WINDOW_SEC = 1.25

user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32
user32.GetAsyncKeyState.argtypes = [ctypes.c_int]
user32.GetAsyncKeyState.restype = ctypes.c_short


class RAWINPUTDEVICE(ctypes.Structure):
    _fields_ = [
        ("usUsagePage", wintypes.USHORT),
        ("usUsage", wintypes.USHORT),
        ("dwFlags", wintypes.DWORD),
        ("hwndTarget", wintypes.HWND),
    ]


WNDPROCTYPE = ctypes.WINFUNCTYPE(
    ctypes.c_ssize_t, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM
)


class WNDCLASSEXW(ctypes.Structure):
    _fields_ = [
        ("cbSize", wintypes.UINT),
        ("style", wintypes.UINT),
        ("lpfnWndProc", WNDPROCTYPE),
        ("cbClsExtra", ctypes.c_int),
        ("cbWndExtra", ctypes.c_int),
        ("hInstance", wintypes.HINSTANCE),
        ("hIcon", wintypes.HICON),
        ("hCursor", wintypes.HANDLE),
        ("hbrBackground", wintypes.HBRUSH),
        ("lpszMenuName", wintypes.LPCWSTR),
        ("lpszClassName", wintypes.LPCWSTR),
        ("hIconSm", wintypes.HICON),
    ]


def is_pressed(vk):
    return (user32.GetAsyncKeyState(vk) & 0x8000) != 0


class TelemetryState:
    def __init__(self):
        self.lock = threading.Lock()
        self.running = True
        self.keys = {"W": False, "A": False, "S": False, "D": False, "Q": False, "E": False}
        self.dodge_start = 0.0
        self.dodge_active = False
        self.last_jump_ts = 0.0
        self.last_boost_ts = 0.0
        self.jb_delta_ms = None
        self.socd_ws = False
        self.socd_ad = False
        self.socd_total_ms = 0.0
        self.raw_mouse_hz = 0
        self.raw_jitter_ms = 0.0
        self.guard_state = "UNLOCKED"


def raw_input_worker(state):
    """Dedicated hidden Win32 message-only window capturing real WM_INPUT mouse packets."""
    packet_times = []
    last_calc = time.perf_counter()

    def wnd_proc(hwnd, msg, wparam, lparam):
        nonlocal last_calc
        if msg == WM_INPUT:
            now = time.perf_counter()
            packet_times.append(now)
            if now - last_calc >= 0.5:
                if len(packet_times) >= 3:
                    dts = [(packet_times[i] - packet_times[i - 1]) * 1000.0 for i in range(1, len(packet_times))]
                    # Filter idle pauses > 50ms
                    active_dts = [d for d in dts if d <= 50.0]
                    if len(active_dts) >= 2:
                        avg_dt = sum(active_dts) / len(active_dts)
                        hz = int(round(1000.0 / avg_dt)) if avg_dt > 0 else 0
                        jitter = sum(abs(d - avg_dt) for d in active_dts) / len(active_dts)
                        with state.lock:
                            state.raw_mouse_hz = min(hz, 8000)
                            state.raw_jitter_ms = jitter
                else:
                    with state.lock:
                        state.raw_mouse_hz = 0
                        state.raw_jitter_ms = 0.0
                packet_times.clear()
                last_calc = now
            return 0
        return user32.DefWindowProcW(hwnd, msg, wparam, lparam)

    wnd_proc_ref = WNDPROCTYPE(wnd_proc)
    hinst = kernel32.GetModuleHandleW(None)
    cls_name = f"FN_RawInput_{os.getpid()}"

    wc = WNDCLASSEXW()
    wc.cbSize = ctypes.sizeof(WNDCLASSEXW)
    wc.lpfnWndProc = wnd_proc_ref
    wc.hInstance = hinst
    wc.lpszClassName = cls_name
    user32.RegisterClassExW(ctypes.byref(wc))

    hwnd = user32.CreateWindowExW(0, cls_name, "FN_RAW", 0, 0, 0, 0, 0, HWND_MESSAGE, None, hinst, None)
    rid = RAWINPUTDEVICE(0x01, 0x02, RIDEV_INPUTSINK, hwnd)
    user32.RegisterRawInputDevices(ctypes.byref(rid), 1, ctypes.sizeof(RAWINPUTDEVICE))

    msg = wintypes.MSG()
    while state.running and user32.GetMessageW(ctypes.byref(msg), hwnd, 0, 0) > 0:
        user32.TranslateMessage(ctypes.byref(msg))
        user32.DispatchMessageW(ctypes.byref(msg))


def check_curve_guard_hash():
    if not os.path.exists(LOCK_FILE):
        return "UNLOCKED"
    try:
        with open(LOCK_FILE, "r", encoding="utf-8") as f:
            cfg = json.load(f)
        target = cfg.get("target_file", "")
        expected = str(cfg.get("sha256", "")).upper()
        if not target or not os.path.exists(target) or not expected:
            return "DRIFT"
        h = hashlib.sha256()
        with open(target, "rb") as tf:
            for chunk in iter(lambda: tf.read(65536), b""):
                h.update(chunk)
        return "OK" if h.hexdigest().upper() == expected else "DRIFT"
    except Exception:
        return "DRIFT"


def polling_worker(state):
    prev_jump = False
    prev_boost = False
    last_t = time.perf_counter()
    last_guard_check = 0.0

    while state.running:
        now = time.perf_counter()
        dt_ms = (now - last_t) * 1000.0
        last_t = now

        if now - last_guard_check >= 5.0:
            g_status = check_curve_guard_hash()
            last_guard_check = now
            with state.lock:
                state.guard_state = g_status

        w, a, s, d = is_pressed(VK_W), is_pressed(VK_A), is_pressed(VK_S), is_pressed(VK_D)
        q, e = is_pressed(VK_Q), is_pressed(VK_E)
        jump = is_pressed(VK_RBUTTON) or is_pressed(VK_2)
        boost = is_pressed(VK_LBUTTON) or is_pressed(VK_1)
        socd_ws, socd_ad = (w and s), (a and d)

        with state.lock:
            state.keys.update({"W": w, "A": a, "S": s, "D": d, "Q": q, "E": e})
            state.socd_ws = socd_ws
            state.socd_ad = socd_ad
            if socd_ws or socd_ad:
                state.socd_total_ms += dt_ms

            if jump and not prev_jump:
                state.dodge_start = now
                state.dodge_active = True
                state.last_jump_ts = now
                if state.last_boost_ts > 0 and abs(now - state.last_boost_ts) <= 0.25:
                    state.jb_delta_ms = int((now - state.last_boost_ts) * 1000.0)

            if boost and not prev_boost:
                state.last_boost_ts = now
                if state.last_jump_ts > 0 and abs(now - state.last_jump_ts) <= 0.25:
                    state.jb_delta_ms = int((now - state.last_jump_ts) * 1000.0)

            if state.dodge_active and (now - state.dodge_start) >= DODGE_WINDOW_SEC:
                state.dodge_active = False

        prev_jump, prev_boost = jump, boost
        time.sleep(0.002)


class XRayHudApp:
    def __init__(self, state, offset_y=160):
        self.state = state
        self.width = 252
        self.height = 102

        self.root = tk.Tk()
        self.root.title("FN X-RAY HUD")
        self.root.overrideredirect(True)
        self.root.wm_attributes("-topmost", True)
        self.root.wm_attributes("-alpha", 0.86)
        self.root.configure(bg="#0B0F17")

        screen_w = self.root.winfo_screenwidth()
        pos_x = screen_w - self.width - 14
        pos_y = offset_y
        self.root.geometry(f"{self.width}x{self.height}+{pos_x}+{pos_y}")

        self.canvas = tk.Canvas(
            self.root, width=self.width, height=self.height,
            bg="#0B0F17", highlightthickness=1, highlightbackground="#1E2D3D",
        )
        self.canvas.pack(fill="both", expand=True)

        # Row 1: Guard Dot + Title + REAL Raw Input Mouse Hz & Jitter
        self.guard_dot = self.canvas.create_oval(10, 10, 18, 18, fill="#64748B", outline="")
        self.canvas.create_text(24, 14, anchor="w", text="X-RAY", fill="#00D2FF", font=("Consolas", 9, "bold"))
        self.raw_text = self.canvas.create_text(242, 14, anchor="e", text="RAW: ---Hz | 0.00ms", fill="#94A3B8", font=("Consolas", 8))

        # Row 2: Dodge 1.25s Bar
        self.canvas.create_text(10, 35, anchor="w", text="DODGE", fill="#CBD5E1", font=("Consolas", 8, "bold"))
        self.canvas.create_rectangle(54, 29, 198, 41, fill="#162032", outline="#243447")
        self.dodge_bar = self.canvas.create_rectangle(55, 30, 55, 40, fill="#00E5FF", outline="")
        self.dodge_txt = self.canvas.create_text(242, 35, anchor="e", text="READY", fill="#64748B", font=("Consolas", 8, "bold"))

        # Row 3: WASD + Q/E + Fast Aerial J-B Delta
        self.key_boxes, self.key_labels = {}, {}
        x_start = 10
        for k in ["Q", "W", "E", "A", "S", "D"]:
            self.key_boxes[k] = self.canvas.create_rectangle(x_start, 51, x_start + 18, 67, fill="#162032", outline="#243447")
            self.key_labels[k] = self.canvas.create_text(x_start + 9, 59, text=k, fill="#64748B", font=("Consolas", 8, "bold"))
            x_start += 21
        self.jb_text = self.canvas.create_text(242, 59, anchor="e", text="J-B: --ms", fill="#94A3B8", font=("Consolas", 8))

        # Row 4: SOCD Overlap Radar
        self.socd_bg = self.canvas.create_rectangle(10, 76, 242, 93, fill="#111827", outline="#1F2937")
        self.socd_txt = self.canvas.create_text(16, 84, anchor="w", text="SOCD: CLEAN", fill="#10B981", font=("Consolas", 8, "bold"))
        self.socd_ms_txt = self.canvas.create_text(236, 84, anchor="e", text="0ms", fill="#64748B", font=("Consolas", 8))

        self.root.update_idletasks()
        self._apply_click_through()
        self._render_tick()

    def _apply_click_through(self):
        wid = self.root.winfo_id()
        hwnd = user32.GetParent(wid) or wid
        style = user32.GetWindowLongW(hwnd, GWL_EXSTYLE)
        style |= WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE
        user32.SetWindowLongW(hwnd, GWL_EXSTYLE, style)

    def _render_tick(self):
        now = time.perf_counter()
        with self.state.lock:
            keys = dict(self.state.keys)
            dodge_active, dodge_start = self.state.dodge_active, self.state.dodge_start
            jb_delta = self.state.jb_delta_ms
            socd_ws, socd_ad, socd_ms = self.state.socd_ws, self.state.socd_ad, int(self.state.socd_total_ms)
            raw_hz, raw_jit = self.state.raw_mouse_hz, self.state.raw_jitter_ms
            guard = self.state.guard_state

        dot_color = "#10B981" if guard == "OK" else ("#EF4444" if guard == "DRIFT" else "#64748B")
        self.canvas.itemconfig(self.guard_dot, fill=dot_color)

        raw_col = "#10B981" if raw_hz >= 900 else ("#F59E0B" if raw_hz >= 400 else "#94A3B8")
        self.canvas.itemconfig(self.raw_text, text=f"RAW:{raw_hz:4d}Hz|{raw_jit:4.2f}ms", fill=raw_col)

        if dodge_active:
            rem = max(0.0, DODGE_WINDOW_SEC - (now - dodge_start))
            bar_x = 55 + int(142 * (rem / DODGE_WINDOW_SEC))
            bar_col = "#00E5FF" if rem > 0.45 else "#F59E0B"
            self.canvas.coords(self.dodge_bar, 55, 30, bar_x, 40)
            self.canvas.itemconfig(self.dodge_bar, fill=bar_col)
            self.canvas.itemconfig(self.dodge_txt, text=f"{rem:4.2f}s", fill=bar_col)
        else:
            self.canvas.coords(self.dodge_bar, 55, 30, 55, 40)
            self.canvas.itemconfig(self.dodge_txt, text="READY", fill="#64748B")

        for k, pressed in keys.items():
            if pressed:
                is_conf = (k in ("W", "S") and socd_ws) or (k in ("A", "D") and socd_ad)
                self.canvas.itemconfig(self.key_boxes[k], fill="#EF4444" if is_conf else "#00D2FF")
                self.canvas.itemconfig(self.key_labels[k], fill="#0B0F17")
            else:
                self.canvas.itemconfig(self.key_boxes[k], fill="#162032")
                self.canvas.itemconfig(self.key_labels[k], fill="#64748B")

        if jb_delta is not None:
            abs_d = abs(jb_delta)
            jb_col = "#10B981" if abs_d <= 35 else ("#F59E0B" if abs_d <= 80 else "#EF4444")
            self.canvas.itemconfig(self.jb_text, text=f"J-B:{jb_delta:+4d}ms", fill=jb_col)

        if socd_ws or socd_ad:
            tags = ("W+S " if socd_ws else "") + ("A+D" if socd_ad else "")
            self.canvas.itemconfig(self.socd_bg, fill="#450A0A", outline="#EF4444")
            self.canvas.itemconfig(self.socd_txt, text=f"SOCD: {tags.strip()}", fill="#FCA5A5")
            self.canvas.itemconfig(self.socd_ms_txt, text=f"{socd_ms}ms", fill="#FCA5A5")
        else:
            self.canvas.itemconfig(self.socd_bg, fill="#111827", outline="#1F2937")
            self.canvas.itemconfig(self.socd_txt, text="SOCD: CLEAN", fill="#10B981")
            self.canvas.itemconfig(self.socd_ms_txt, text=f"{socd_ms}ms", fill="#64748B")

        self.root.after(16, self._render_tick)

    def run(self):
        try:
            self.root.mainloop()
        finally:
            self.state.running = False


if __name__ == "__main__":
    y_off = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 160
    shared = TelemetryState()
    threading.Thread(target=raw_input_worker, args=(shared,), daemon=True).start()
    threading.Thread(target=polling_worker, args=(shared,), daemon=True).start()
    XRayHudApp(shared, offset_y=y_off).run()