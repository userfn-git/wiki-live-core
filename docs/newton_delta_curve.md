# Newton Delta Curve Specification (Wiki Life Core)

## 1. Overview
The **Newton Delta Curve (`dC`)** measures the real-time first derivative of the Rational Cubic Bezier response curve (`dB/dt`) alongside linear acceleration (`a = dv/dt`, Newton 2nd Law `F = m * a` with `m = 180 kg`) inside `fn_telemetry_hud.py`.

## 2. Core Equations
- **Curve Velocity (`raw_dc`):** `clamp(((bez_gain - prev_bez_gain) / dt) * 0.14, -1.0, 1.0)`
- **Smoothed Delta (`delta_curve`):** Exponential low-pass filter (`tau = 0.012s`) for 240Hz real-time display.
- **Linear Acceleration (`accel_uu_s2`):** `clamp((spd_uu - prev_spd_uu) / dt, -6000.0, 6000.0)`

## 3. HUD Visualization & Telemetry
- **Canvas Color:** Magenta (`#E879F9`), centered around the `0.50` dashed reference line (`+dC` rises above mid-line on snap/acceleration; `-dC` dips below on release/deceleration).
- **Metrics Bar:** `dC:+0.00` live readout.
- **JSON Telemetry Fields:** `delta_curve` and `accel_uu_s2` logged per input edge event.