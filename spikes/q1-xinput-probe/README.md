# q1-xinput-probe: Q1 and Q2

Prints every XInput state change on slots 0–3 with a millisecond timestamp (buttons, triggers, sticks). Stop with Ctrl+C.

## Q1: does a whitelisted program still read the hidden Nova 2 Lite?

Needs [HidHide](https://github.com/nefarius/HidHide) installed. Nova 2 Lite in XBOX mode (dongle or cable).

1. Run `q1-xinput-probe.exe` and move a stick. **Expected:** a slot shows `CONNECTED` and the values change.
2. In the HidHide Configuration Client, *Devices* tab: tick the Nova 2 Lite and enable *Device Hiding*. Restart the probe and move a stick. **Expected:** nothing is printed, which proves hiding also covers XInput.
3. *Applications* tab: add `q1-xinput-probe.exe` and restart the probe. **Expected (Q1 = yes):** it reads the pad again.
4. Check that `joy.cpl` (Windows Game Controllers) does **not** list the pad.

If step 3 fails, plan B from the PRD applies: read the pad through raw HID or SDL.

## Q2: what does a back button send?

1. In GameSir Connect, set the back button (L4) to a macro that presses a chord nobody uses while driving, e.g. **LB + RB + RS**.
2. With the probe running, **tap** L4 once, then **hold** it for ~2 s.
3. Read the timestamps. **Plan A works if** the chord stays down for the whole hold (one line with `LB RB RS`, then a release ~2000 ms later), or repeats with gaps of a few ms (looped macro). It fails if the chord only pulses briefly.

## Answer

**Q1 = yes, Q2 = plan A works with a looped macro, and the Nova 2 Lite vibrates** (2026-11-30, bare-metal Windows 11 24H2 build 26100, HidHide 1.5.230, ViGEmBus 1.22, GameSir Connect 1.16.7, Nova firmware 8201, `../dual-boot-check.ps1`).

The Nova 2 Lite in XBOX mode on its 2.4 GHz dongle does **not** use `045E:028E`. It keeps the GameSir ID `3537:1098`, with the Xbox 360 driver on interface `MI_00` (class `XnaComposite`) and HID interfaces next to it: `IG_04` (gamepad), `MI_01` (consumer control) and `MI_02` (vendor channel, used by GameSir Connect). Find the pad by class `XnaComposite`, not by ID.

### Q1 with the real dongle

All five interfaces hidden, cloaking on:

| Step | Who reads | XInput state changes in 5 s |
|---|---|---|
| Not hidden | exe not whitelisted | 988 |
| Hidden | exe not whitelisted | 0 |
| Hidden | `q1-xinput-probe.exe` whitelisted | 1022 |

`joy.cpl` does not list the hidden Nova. So R3/R8 can read the Nova through XInput while games see only the virtual pad.

### Q2: the back-button macro

| GameSir Connect macro | What XInput sees | Verdict |
|---|---|---|
| Recorded timeline, single press, no loop (run 1) | a fixed ~1.9 s sequence whatever the hold; LB+RB+RS together for only ~129 ms | pulsed: fails |
| LB, RB and R3 starting together (interval 0 ms), same duration, **Loop on** (run 2) | the chord repeats while L4/R4 is held: 3.8 s holds, gaps of 4–9 ms (one poll) inside, 360–750 ms between presses; nothing stuck after release | **works** |

So plan A holds, with two rules for R11: set the macro with Loop on (the setup guide must say so), and treat the chord as held across gaps of up to ~20 ms (debounce). A tap still gives a ~140 ms chord, so a tap of L4/R4 alone is a short layer press.

### Rumble on the Nova

`XInputSetState` on the Nova's slot (left 65535, then right 40000) was felt on the controller: the output side of R7/R14 works through the dongle.

### Earlier: Q1 mechanism in the WinLab VM

**Q1 mechanism = yes** (2026-11-24, WinLab VM, `../winlab-check.ps1`, HidHide 1.4.181). The ViGEm pad from `q4-vigem-pad` stood in for the Nova 2 Lite: Windows drives both with the same Xbox 360 driver (class `XnaComposite`, `USB\VID_045E&PID_028E`).

| Step | Who reads | Sees the pad |
|---|---|---|
| Not hidden | any exe | yes |
| Hidden, cloaking on | exe not whitelisted | no |
| Hidden, `q1-xinput-probe.exe` whitelisted | that exe | yes |
| Same | another exe | no |

So hiding covers XInput, and the whitelist gives it back. The real Nova 2 Lite and Q2 need bare-metal Windows (done above): a VM on a Linux host cannot run them: the dongle picks its mode on the first USB enumeration, which the host does, and without a Windows host it falls back from `045E:028E` (XBOX) to `054C:09CC` (DS4) within a second.

Findings for R3/R4:

- The program sees its own virtual pad on XInput next to the Nova 2 Lite. It must know which slot is its own, or it reads its own output back.
- The ViGEm pad is `045E:028E`; the Nova 2 Lite on its dongle is `3537:1098` (on a cable it may report `045E:028E`). Both use the Xbox 360 driver (class `XnaComposite`). To hide only the physical pad, tell them apart by parent: the virtual one hangs off the ViGEm bus (a `ROOT\` device).
- A second ViGEm pad can stand in for the Nova 2 Lite in automated tests on Windows.
