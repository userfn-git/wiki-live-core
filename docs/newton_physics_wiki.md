# FN_PHYSICS_ENGINE — Newton-Euler & Rational Bezier Architecture (WikiLife Reference)

## 1. Overview & Runtime Constraints
- **Target Hardware:** Logitech G502 X (1000Hz Polling) + PRO X 60 Keyboard
- **Runtime:** Logitech G HUB Pure Lua 5.4 (`E:\Lua\scripts\newton_unified_ghub_54.lua`)
- **Compliance:** Strictly < 250 lines, zero `local` keywords, global state architecture bound under `OnEvent(event, arg, family)`.

## 2. Mathematical & Physical Equations
- **Linear Velocity Integration (240Hz Fixed Timestep $\Delta t = 1/240\text{ s}$):**
  $$v_y(t + \Delta t) = \text{clamp}\left(v_y(t) + (a_{\text{throttle}} + a_{\text{boost}} - a_{\text{brake}} - c_d v_y |v_y|) \Delta t, -1410, v_{\max}\right)$$
- **Radial Deadzone & Curve Scaling ($\text{Deadzone} = 0.05, \gamma = 1.27$):**
  $$u_{\text{curved}} = \left(\frac{\text{clamp}(|u| - 0.05, 0, 0.95)}{0.95}\right)^{1.27}$$
- **Rational Cubic Bezier Pulse:**
  $$B(t) = \frac{(1-t)^3 P_0 + 3(1-t)^2 t w_1 P_1 + 3(1-t) t^2 w_2 P_2 + t^3 P_3}{(1-t)^3 + 3(1-t)^2 t w_1 + 3(1-t) t^2 w_2 + t^3}$$

## 3. Logitech G502 X Control Matrix
| Button | `arg` | Action | Key / Physics Binding |
| :--- | :---: | :--- | :--- |
| Middle Click | `3` | Engine Master Toggle | `[FN_PHYSICS_ENGINE] >> ENGINE ON / OFF` |
| Left Click | `1` | Boost State (`2300 uu/s` cap) | `IS_BOOSTING = true/false` |
| Right Click | `2` | Jump / Airborne State | `IS_AIRBORNE = true/false` |
| Side Front (`G6`) | `6` | Air Roll Left | `PressKey("q")` + Negative Bezier Pulse |
| Side Rear (`G4`) | `4` | Air Roll Right | `PressKey("e")` + Positive Bezier Pulse |
| Side Mid (`G5`) | `5` | Directional Wavedash | Ground Reset + Pre-Aligned Roll |
| Index (`G7` / `G8`) | `7 / 8` | `f_brake` Calibration | $\pm 250\text{ uu/s}^2$ & Velocity Reset |