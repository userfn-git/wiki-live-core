-- ==============================================================================
-- FN LUAJIT FFI BRIDGE v5.2 (W-ONLY SOCD | Q/E AIR-ROLL SOCD | 3D NEWTON-EULER)
-- Active ONLY inside Rocket League (Exclusive Fullscreen Compatible)
-- Architecture:
--   W         = W-Only SOCD Priority (S is 100% REMOVED from SOCD)
--   Q / E     = Hardware Air-Roll SOCD (Last-Input Priority, Anti-Jitter Locked)
--               + Newton-Euler Roll Axis: tau_x = Ix * alpha_x + gyro_x
--   S         = 100% Untouched -> Full Wikipedia Impulse-Momentum (J=F*dt, p=m*v)
--   D / A     = 100% Untouched -> Full Wikipedia Newton-Euler Yaw + Slip (1.27)
--   LMB/LShift= 100% MANUAL & UNTOUCHED | F8 = Pause/Resume | F9 = Clean Exit
-- ==============================================================================
local ffi = require("ffi")
local bit = require("bit")

ffi.cdef[[
    typedef uint16_t  WORD;
    typedef uint32_t  DWORD;
    typedef int32_t   LONG;
    typedef int64_t   LONGLONG;
    typedef uintptr_t ULONG_PTR;
    typedef void*     HWND;
    typedef int       BOOL;

    typedef struct {
        LONG dx; LONG dy; DWORD mouseData; DWORD dwFlags; DWORD time; ULONG_PTR dwExtraInfo;
    } MOUSEINPUT;

    typedef struct {
        WORD wVk; WORD wScan; DWORD dwFlags; DWORD time; ULONG_PTR dwExtraInfo;
    } KEYBDINPUT;

    typedef struct {
        DWORD uMsg; WORD wParamL; WORD wParamH;
    } HARDWAREINPUT;

    typedef struct {
        DWORD type;
        union { MOUSEINPUT mi; KEYBDINPUT ki; HARDWAREINPUT hi; };
    } INPUT;

    unsigned int SendInput(unsigned int cInputs, INPUT* pInputs, int cbSize);
    short GetAsyncKeyState(int vKey);
    HWND GetForegroundWindow(void);
    int GetWindowTextA(HWND hWnd, char* lpString, int nMaxCount);
    void Sleep(DWORD dwMilliseconds);
    BOOL QueryPerformanceCounter(LONGLONG* lpPerformanceCount);
    BOOL QueryPerformanceFrequency(LONGLONG* lpFrequency);
    unsigned int timeBeginPeriod(unsigned int uPeriod);
    unsigned int timeEndPeriod(unsigned int uPeriod);
]]

local user32   = ffi.load("user32")
local kernel32 = ffi.load("kernel32")
local winmm    = ffi.load("winmm")

winmm.timeBeginPeriod(1)

local qpc_freq = ffi.new("LONGLONG[1]")
kernel32.QueryPerformanceFrequency(qpc_freq)
local QPC_FREQ = tonumber(qpc_freq[0])

local function now_sec()
    local c = ffi.new("LONGLONG[1]")
    kernel32.QueryPerformanceCounter(c)
    return tonumber(c[0]) / QPC_FREQ
end

local INPUT_KEYBOARD = 1
local KEYEVENTF_KEYUP, KEYEVENTF_SCANCODE = 0x0002, 0x0008
local INPUT_SIZE = ffi.sizeof("INPUT")

-- ONLY W, Q, E exist in SendInput map: S, D, A, LShift, LMB can NEVER be touched
local SCANCODE_MAP = {
    w = 0x11,
    q = 0x10,
    e = 0x12
}

local VK_W   = 0x57
local VK_A   = 0x41
local VK_S   = 0x53
local VK_D   = 0x44
local VK_Q   = 0x51
local VK_E   = 0x45
local VK_LMB = 0x01
local VK_F8  = 0x77
local VK_F9  = 0x78

local function is_down(vk)
    return bit.band(user32.GetAsyncKeyState(vk), 0x8000) ~= 0
end

local function is_rl_active()
    local hwnd = user32.GetForegroundWindow()
    if hwnd == nil then return false end
    local buf = ffi.new("char[256]")
    local len = user32.GetWindowTextA(hwnd, buf, 256)
    if len <= 0 then return false end
    return string.find(ffi.string(buf, len), "Rocket League", 1, true) ~= nil
end

local function send_key(key_name, is_up)
    local sc = SCANCODE_MAP[key_name]
    if not sc then return end
    local inp = ffi.new("INPUT[1]")
    inp[0].type = INPUT_KEYBOARD
    inp[0].ki.wVk = 0
    inp[0].ki.wScan = sc
    inp[0].ki.dwFlags = is_up and bit.bor(KEYEVENTF_SCANCODE, KEYEVENTF_KEYUP) or KEYEVENTF_SCANCODE
    user32.SendInput(1, inp, INPUT_SIZE)
end

-- ==============================================================================
-- 1. W-ONLY SOCD PRIORITY GATE (S IS 100% UNTOUCHED)
-- ==============================================================================
local W_SOCD = { prev_w = false }

local function process_w_only_socd(w_down)
    if w_down and not W_SOCD.prev_w then
        send_key("w", false)
    end
    W_SOCD.prev_w = w_down
end

-- ==============================================================================
-- 2. ANTI-JITTER SOCD FOR Q & E (DIRECTIONAL AIR ROLL LEFT / RIGHT)
-- ==============================================================================
local QE_SOCD = {
    prev_q     = false,
    prev_e     = false,
    suppressed = nil -- "q", "e", or nil
}

local function process_qe_socd(q_down, e_down)
    -- Fresh press on E while Q is held -> suppress Q cleanly once
    if e_down and not QE_SOCD.prev_e then
        if q_down and QE_SOCD.suppressed ~= "q" then
            send_key("q", true)
            QE_SOCD.suppressed = "q"
        end
    -- Fresh press on Q while E is held -> suppress E cleanly once
    elseif q_down and not QE_SOCD.prev_q then
        if e_down and QE_SOCD.suppressed ~= "e" then
            send_key("e", true)
            QE_SOCD.suppressed = "e"
        end
    end

    if not q_down and not e_down then
        QE_SOCD.suppressed = nil
    end

    QE_SOCD.prev_q = q_down
    QE_SOCD.prev_e = e_down
end

-- ==============================================================================
-- 3. FULL 3D WIKIPEDIA NEWTON-EULER + IMPULSE-MOMENTUM SOLVER (S, D, A, Q, E)
--    F   = dp/dt = m * a_cm  |  J = integral(F dt) = delta_p
--    tau = I_cm * alpha + omega x (I_cm * omega)   [3-Axis: Roll X, Pitch Y, Yaw Z]
-- ==============================================================================
local NEWTON = {
    sharpness    = 1.27,
    mass_kg      = 180.0,
    Ix           = 55.0,    -- Roll inertia (Q/E)
    Iy           = 75.0,    -- Pitch inertia (W/S)
    Iz           = 85.0,    -- Yaw inertia (A/D)
    f_throttle   = 1600.0,
    f_boost      = 991.66,
    f_brake      = 6300.0,
    f_reverse    = 1600.0,
    a_coast_drag = 5.25,
    v_max_ms     = 23.0,
    v_rev_max    = -14.1,
    v_forward    = 0.0,
    v_side       = 0.0,
    p_linear     = 0.0,
    J_accum_s    = 0.0,
    wx = 0.0, wy = 0.0, wz = 0.0,
    last_log_t   = 0.0
}

local function update_3d_newton_euler(w_down, s_down, a_down, d_down, q_down, e_down, lmb_down, dt, t_now)
    local v_prev = NEWTON.v_forward
    local f_net  = 0.0

    -- A. Linear Force & Impulse on S and W
    if s_down and not w_down then
        f_net = (NEWTON.v_forward > 0.05) and -NEWTON.f_brake or -NEWTON.f_reverse
        NEWTON.J_accum_s = NEWTON.J_accum_s + (f_net * dt)
        NEWTON.v_forward = math.max(NEWTON.v_rev_max, NEWTON.v_forward + ((f_net / NEWTON.mass_kg) * dt))
    elseif w_down then
        NEWTON.J_accum_s = 0.0
        f_net = NEWTON.f_throttle + (lmb_down and NEWTON.f_boost or 0.0)
        NEWTON.v_forward = math.min(NEWTON.v_max_ms, NEWTON.v_forward + ((f_net / NEWTON.mass_kg) * dt))
    else
        NEWTON.J_accum_s = 0.0
        if math.abs(NEWTON.v_forward) > 0.05 then
            local sign = (NEWTON.v_forward > 0) and -1.0 or 1.0
            f_net = sign * (NEWTON.mass_kg * NEWTON.a_coast_drag)
            NEWTON.v_forward = NEWTON.v_forward + (sign * NEWTON.a_coast_drag * dt)
            if (sign < 0 and NEWTON.v_forward < 0) or (sign > 0 and NEWTON.v_forward > 0) then
                NEWTON.v_forward = 0.0
            end
        else
            NEWTON.v_forward = 0.0
        end
    end

    NEWTON.p_linear = NEWTON.mass_kg * NEWTON.v_forward
    local delta_p   = NEWTON.mass_kg * (NEWTON.v_forward - v_prev)

    -- B. 3-Axis Newton-Euler Rotational Dynamics: tau = I * alpha + omega x (I * omega)
    local eff_q = q_down and (QE_SOCD.suppressed ~= "q")
    local eff_e = e_down and (QE_SOCD.suppressed ~= "e")
    local roll_in  = (eff_e and 1.0 or 0.0) - (eff_q and 1.0 or 0.0)
    local steer_in = (d_down and 1.0 or 0.0) - (a_down and 1.0 or 0.0)

    local tau_x_in = roll_in  * 380.0 * NEWTON.sharpness
    local tau_y_in = (s_down and -180.0 or 0.0)
    local tau_z_in = steer_in * 460.0 * NEWTON.sharpness

    -- Full 3D Gyroscopic Cross-Product: omega x (I * omega)
    local gyro_x = NEWTON.wy * (NEWTON.Iz * NEWTON.wz) - NEWTON.wz * (NEWTON.Iy * NEWTON.wy)
    local gyro_y = NEWTON.wz * (NEWTON.Ix * NEWTON.wx) - NEWTON.wx * (NEWTON.Iz * NEWTON.wz)
    local gyro_z = NEWTON.wx * (NEWTON.Iy * NEWTON.wy) - NEWTON.wy * (NEWTON.Ix * NEWTON.wx)

    local alpha_x = (tau_x_in - gyro_x) / NEWTON.Ix
    local alpha_y = (tau_y_in - gyro_y) / NEWTON.Iy
    local alpha_z = (tau_z_in - gyro_z) / NEWTON.Iz

    if roll_in ~= 0.0 then
        NEWTON.wx = math.max(-5.5, math.min(5.5, NEWTON.wx + (alpha_x * dt)))
    else
        NEWTON.wx = NEWTON.wx * math.max(0.0, 1.0 - (12.0 * dt))
    end

    if s_down then
        NEWTON.wy = math.max(-5.5, math.min(5.5, NEWTON.wy + (alpha_y * dt)))
    else
        NEWTON.wy = NEWTON.wy * math.max(0.0, 1.0 - (10.0 * dt))
    end

    if steer_in ~= 0.0 then
        NEWTON.wz = math.max(-5.5, math.min(5.5, NEWTON.wz + (alpha_z * dt)))
    else
        NEWTON.wz = NEWTON.wz * math.max(0.0, 1.0 - (12.0 * dt))
    end

    NEWTON.v_side = math.abs(NEWTON.v_forward * NEWTON.wz * 0.18)
    local denom = NEWTON.v_side + math.abs(NEWTON.v_forward)
    local slip_ratio = (denom > 0.01) and (NEWTON.v_side / denom) or 0.0

    -- Total Mechanical Power P = F*v + tau_x*wx + tau_y*wy + tau_z*wz
    local power_w = (f_net * NEWTON.v_forward) + (tau_x_in * NEWTON.wx) + (tau_y_in * NEWTON.wy) + (tau_z_in * NEWTON.wz)

    if (t_now - NEWTON.last_log_t) >= 0.35 then
        if roll_in ~= 0.0 then
            NEWTON.last_log_t = t_now
            print(string.format("[SOCD-ROLL %s | 1.27] tau_x=%5.0f N.m | wx=%5.2f rad/s | gyro_x=%5.1f | P=%7.0f W",
                (roll_in > 0 and "E" or "Q"), tau_x_in, NEWTON.wx, gyro_x, power_w))
        elseif s_down then
            NEWTON.last_log_t = t_now
            print(string.format("[NEWTON-S | IMPULSE] v=%5.1f m/s | p=%7.1f | J=%7.1f N.s | dp=%5.1f | P=%7.0f W",
                NEWTON.v_forward, NEWTON.p_linear, NEWTON.J_accum_s, delta_p, power_w))
        elseif steer_in ~= 0.0 then
            NEWTON.last_log_t = t_now
            print(string.format("[NEWTON-%s | 1.27] v=%5.1f m/s | tau_z=%5.0f N.m | wz=%5.2f | Slip=%.2f | P=%7.0f W",
                (steer_in > 0 and "D" or "A"), NEWTON.v_forward, tau_z_in, NEWTON.wz, slip_ratio, power_w))
        end
    end
end

print("=========================================================================")
print(" [FN LUAJIT BRIDGE v5.2] W = SOCD | Q/E = AIR-ROLL SOCD | 3D NEWTON-EULER")
print(" S/D/A = 100% UNTOUCHED (IMPULSE + EULER 1.27) | F8 = PAUSE | F9 = EXIT")
print("=========================================================================")

local active = true
local last_t = now_sec()

while true do
    local t_now = now_sec()
    local dt = math.max(0.001, math.min(0.050, t_now - last_t))
    last_t = t_now

    if is_down(VK_F9) then
        print("\n[BRIDGE v5.2] F9 pressed. Releasing 1ms timer & exiting cleanly...")
        break
    end

    if is_down(VK_F8) then
        active = not active
        QE_SOCD.suppressed = nil
        print(string.format("[BRIDGE v5.2] Status: %s", active and "ACTIVE" or "PAUSED"))
        kernel32.Sleep(250)
    end

    if active and is_rl_active() then
        local w_down   = is_down(VK_W)
        local s_down   = is_down(VK_S)
        local a_down   = is_down(VK_A)
        local d_down   = is_down(VK_D)
        local q_down   = is_down(VK_Q)
        local e_down   = is_down(VK_E)
        local lmb_down = is_down(VK_LMB)

        process_w_only_socd(w_down)
        process_qe_socd(q_down, e_down)
        update_3d_newton_euler(w_down, s_down, a_down, d_down, q_down, e_down, lmb_down, dt, t_now)
    else
        QE_SOCD.suppressed = nil
    end

    kernel32.Sleep(1)
end

winmm.timeEndPeriod(1)


