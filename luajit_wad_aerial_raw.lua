-- E:\Lua\scripts\luajit_w_aerial_raw.lua
-- Win32 SendInput (Hardware Scan Codes): W/S Pitch Isolation + A/D Aerial SOCD Resolution

ffi = require("ffi")
bit = require("bit")

ffi.cdef([[
typedef struct tagKEYBDINPUT {
    uint16_t wVk;
    uint16_t wScan;
    uint32_t dwFlags;
    uint32_t time;
    uintptr_t dwExtraInfo;
} KEYBDINPUT;

typedef struct tagINPUT {
    uint32_t type;
    uint32_t _pad;
    union {
        KEYBDINPUT ki;
        uint8_t _raw[32];
    };
} INPUT;

short GetAsyncKeyState(int vKey);
uint32_t SendInput(uint32_t cInputs, INPUT *pInputs, int cbSize);
int QueryPerformanceCounter(int64_t *lpPerformanceCount);
int QueryPerformanceFrequency(int64_t *lpFrequency);
void Sleep(uint32_t dwMilliseconds);
]])

u32 = ffi.load("user32")
k32 = ffi.load("kernel32")

-- Win32 SendInput Constants
INPUT_KEYBOARD = 1
KEYEVENTF_KEYUP = 0x0002
KEYEVENTF_SCANCODE = 0x0008

-- Hardware Scan Codes (US QWERTY Set 1)
SCAN = {
	W = 0x11,
	A = 0x1E,
	S = 0x1F,
	D = 0x20,
}

-- Virtual-Key Codes (Win32)
VK = {
	LMB = 0x01, -- Boost
	RMB = 0x02, -- Jump
	MMB = 0x04, -- Engine Toggle
	LSHIFT = 0xA0, -- Powerslide / Regular Air Roll
	Q = 0x51, -- Air Roll Left
	E = 0x45, -- Air Roll Right
	W = 0x57, -- Pitch Down (Aerial Active)
	A = 0x41, -- Yaw Left
	S = 0x53, -- Pitch Up
	D = 0x44, -- Yaw Right
}

FN_RawCfg = {
	engine_on = true,
	deadzone = 0.05,
	curve_exp = 1.27,
	w_aerial_gain = 1.20,
	sad_iso_gain = 0.72,
	aerial_hold_ms = 180.0,
	last_jump_ms = 0.0,
	is_airborne = false,
	prev_mmb = false,
	-- Pitch Isolation States
	s_forced_up = false,
	w_reinforced = false,
	-- A/D Aerial SOCD States (Last-Input Priority)
	prev_a = false,
	prev_d = false,
	last_ad_dir = "NONE", -- "A" or "D"
	socd_suppressed = "NONE", -- "A" or "D"
	last_print_ms = 0.0,
}

freq = ffi.new("int64_t[1]")
now_cnt = ffi.new("int64_t[1]")
k32.QueryPerformanceFrequency(freq)
inp_buf = ffi.new("INPUT[1]")
INPUT_SIZE = ffi.sizeof("INPUT") -- 40 bytes on Win64

function SendScanKey(scan_code, is_up)
	ffi.fill(inp_buf, INPUT_SIZE, 0)
	inp_buf[0].type = INPUT_KEYBOARD
	inp_buf[0].ki.wVk = 0
	inp_buf[0].ki.wScan = scan_code
	inp_buf[0].ki.dwFlags = is_up and bit.bor(KEYEVENTF_SCANCODE, KEYEVENTF_KEYUP) or KEYEVENTF_SCANCODE
	inp_buf[0].ki.time = 0
	inp_buf[0].ki.dwExtraInfo = 0x464E3332 -- "FN32"
	return u32.SendInput(1, inp_buf, INPUT_SIZE)
end

function GetTimeMs()
	k32.QueryPerformanceCounter(now_cnt)
	return (tonumber(now_cnt[0]) * 1000.0) / tonumber(freq[0])
end

function IsKeyDown(vk_code)
	return bit.band(u32.GetAsyncKeyState(vk_code), 0x8000) ~= 0
end

function ApplyIsolatedCurve(raw_val, gain, is_isolated)
	if raw_val == 0.0 then
		return 0.0
	end
	norm = (1.0 - FN_RawCfg.deadzone) / (1.0 - FN_RawCfg.deadzone)
	shaped = (norm ^ FN_RawCfg.curve_exp) * gain
	if is_isolated then
		shaped = shaped * 0.65
	end
	return shaped
end

function ResetAerialLatches()
	FN_RawCfg.s_forced_up = false
	FN_RawCfg.w_reinforced = false
	FN_RawCfg.socd_suppressed = "NONE"
end

function EvaluateRawFrame()
	t_ms = GetTimeMs()

	-- Toggle Engine with MMB
	mmb_now = IsKeyDown(VK.MMB)
	if mmb_now and not FN_RawCfg.prev_mmb then
		FN_RawCfg.engine_on = not FN_RawCfg.engine_on
		ResetAerialLatches()
		print(
			string.format(
				"[FN-SOCD-FFI] ENGINE=%s | sizeof(INPUT)=%d | t=%.1fms",
				tostring(FN_RawCfg.engine_on),
				INPUT_SIZE,
				t_ms
			)
		)
	end
	FN_RawCfg.prev_mmb = mmb_now

	if not FN_RawCfg.engine_on then
		return
	end

	w_down = IsKeyDown(VK.W)
	s_down = IsKeyDown(VK.S)
	a_down = IsKeyDown(VK.A)
	d_down = IsKeyDown(VK.D)
	jump_down = IsKeyDown(VK.RMB)
	boost_down = IsKeyDown(VK.LMB)
	roll_down = IsKeyDown(VK.Q) or IsKeyDown(VK.E) or IsKeyDown(VK.LSHIFT)

	-- Track Most Recent A/D Edge for Last-Input SOCD Priority
	if a_down and not FN_RawCfg.prev_a then
		FN_RawCfg.last_ad_dir = "A"
	end
	if d_down and not FN_RawCfg.prev_d then
		FN_RawCfg.last_ad_dir = "D"
	end
	if not a_down and d_down then
		FN_RawCfg.last_ad_dir = "D"
	elseif not d_down and a_down then
		FN_RawCfg.last_ad_dir = "A"
	elseif not a_down and not d_down then
		FN_RawCfg.last_ad_dir = "NONE"
	end
	FN_RawCfg.prev_a = a_down
	FN_RawCfg.prev_d = d_down

	-- Airborne Detection
	if jump_down then
		FN_RawCfg.last_jump_ms = t_ms
	end
	in_jump_window = (t_ms - FN_RawCfg.last_jump_ms) <= FN_RawCfg.aerial_hold_ms
	FN_RawCfg.is_airborne = in_jump_window or (boost_down and roll_down) or (w_down and roll_down)

	w_out = 0.0
	s_out = 0.0
	a_out = 0.0
	d_out = 0.0

	if FN_RawCfg.is_airborne then
		-- 1) W Priority + S Release (0x1F -> UP, 0x11 -> DOWN)
		if w_down then
			w_out = ApplyIsolatedCurve(1.0, FN_RawCfg.w_aerial_gain, false)
			s_out = 0.0
			if s_down and not FN_RawCfg.s_forced_up then
				SendScanKey(SCAN.S, true)
				FN_RawCfg.s_forced_up = true
			end
			if FN_RawCfg.s_forced_up and not FN_RawCfg.w_reinforced then
				SendScanKey(SCAN.W, false)
				FN_RawCfg.w_reinforced = true
			end
		else
			FN_RawCfg.s_forced_up = false
			FN_RawCfg.w_reinforced = false
			if s_down then
				s_out = ApplyIsolatedCurve(1.0, FN_RawCfg.sad_iso_gain, true)
			end
		end

		-- 2) A (0x1E) & D (0x20) Hardware ScanCode SOCD Isolation
		if a_down and d_down then
			if FN_RawCfg.last_ad_dir == "D" then
				-- D was pressed last -> Lift A (0x1E) and reinforce D (0x20)
				if FN_RawCfg.socd_suppressed ~= "A" then
					SendScanKey(SCAN.A, true)
					SendScanKey(SCAN.D, false)
					FN_RawCfg.socd_suppressed = "A"
				end
				a_out = 0.0
				d_out = ApplyIsolatedCurve(1.0, FN_RawCfg.sad_iso_gain, true)
			else
				-- A was pressed last -> Lift D (0x20) and reinforce A (0x1E)
				if FN_RawCfg.socd_suppressed ~= "D" then
					SendScanKey(SCAN.D, true)
					SendScanKey(SCAN.A, false)
					FN_RawCfg.socd_suppressed = "D"
				end
				d_out = 0.0
				a_out = ApplyIsolatedCurve(1.0, FN_RawCfg.sad_iso_gain, true)
			end
		else
			-- Restore normal state as soon as overlap ends
			if FN_RawCfg.socd_suppressed == "A" and a_down then
				SendScanKey(SCAN.A, false)
			elseif FN_RawCfg.socd_suppressed == "D" and d_down then
				SendScanKey(SCAN.D, false)
			end
			FN_RawCfg.socd_suppressed = "NONE"

			if a_down then
				a_out = ApplyIsolatedCurve(1.0, FN_RawCfg.sad_iso_gain, true)
			end
			if d_down then
				d_out = ApplyIsolatedCurve(1.0, FN_RawCfg.sad_iso_gain, true)
			end
		end
	else
		ResetAerialLatches()
		if w_down and not s_down then
			w_out = 1.0
		end
		if s_down and not w_down then
			s_out = 1.0
		end
		if a_down and not d_down then
			a_out = 1.0
		end
		if d_down and not a_down then
			d_out = 1.0
		end
	end

	any_active = w_down or s_down or a_down or d_down or jump_down or boost_down
	if any_active and (t_ms - FN_RawCfg.last_print_ms) >= 15.0 then
		FN_RawCfg.last_print_ms = t_ms
		mode_tag = FN_RawCfg.is_airborne and "AERIAL_SOCD_ACTIVE" or "GROUND_STD"
		print(
			string.format(
				"[%s] W=%.2f S_up=%d | A=%.2f D=%.2f | SOCD_LIFT=%s",
				mode_tag,
				w_out,
				FN_RawCfg.s_forced_up and 1 or 0,
				a_out,
				d_out,
				FN_RawCfg.socd_suppressed
			)
		)
	end
end

print("[FN-SOCD-FFI] Ready | ScanCodes: W=0x11 S=0x1F A=0x1E D=0x20 | MMB=Toggle")
while true do
	EvaluateRawFrame()
	k32.Sleep(1)
end
