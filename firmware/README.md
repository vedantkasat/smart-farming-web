# ESP32 field unit

Firmware for the field unit of the smart farming project. It reads soil
moisture (and air temperature and humidity), decides when to water, runs the
pump relay, writes everything to the same Firebase Realtime Database paths the
web app and Android app already use, and sends the farmer phone alerts over
the unit's Wi-Fi through ntfy, which is free and open source (there is no 4G
module and nothing to pay for).

When the unit is online it takes over from the simulator in the apps: the
apps see `device/source = "esp32"` and a fresh `device/heartbeat`, stop
simulating, and show the real readings. App buttons (Pump ON, OFF, Auto) reach
the pump within about 3 seconds.

| Folder | What is in it |
|---|---|
| `src/config.h` | Pins, sensor models and every setting. Change hardware here only. |
| `src/secrets.example.h` | Template for Wi-Fi, the device account and alert keys. Copy to `src/secrets.h` (never committed). |
| `src/core/` | Decision logic, fault detection, Random Forest, field thresholds. Plain C++, tested on a PC. |
| `src/net/` | Firebase REST client, database sync, ntfy alerts and their texts. Plain C++, tested on a PC. |
| `src/platform/` | ESP32-only parts: HTTPS, sensors, flash storage. |
| `src/main.cpp` | Setup, the main loop and serial commands. |
| `rf/` | Training script for the Random Forest and its results. |
| `test/host/` | PC tests (`make -C firmware/test/host test`). |
| `test/emulator/` | The Firebase code against the local Firebase emulators with the project's real security rules (`firmware/test/emulator/run.sh`). |

## Pin map

Hardware is not final, so every pin below is one `#define` in `src/config.h`.
The board is a standard ESP32 DevKit (ESP32-WROOM-32, 30 or 38 pins).

| Part | ESP32 pin | Why this pin is safe | Power and wiring |
|---|---|---|---|
| Capacitive soil moisture sensor v1.2, AOUT | **GPIO34** (ADC1 ch 6) | ADC1, so it works while Wi-Fi is on (ADC2 does not). Input-only, no boot role. | VCC to **3.3 V** (not 5 V: its output must stay under 3.3 V), GND to GND. Add a **100 kΩ resistor from GPIO34 to GND**, so an unplugged sensor reads about 0 V and is reported as "no valid reading" instead of a random value. Keep the cable under about 3 m. |
| DHT22 temperature and humidity, DATA | **GPIO27** | Not a boot (strapping) pin, no flash or serial role. | VCC to 3.3 V, GND to GND, **10 kΩ pull-up from DATA to 3.3 V** (most DHT22 breakout boards already have one). Optional: set `CLIMATE_SENSOR CLIMATE_NONE` to run without it. |
| Relay module IN (pump or solenoid valve) | **GPIO26** | Not a strapping pin and stays quiet during boot, so the pump cannot pulse on at power-up. The firmware sets it to OFF before anything else. | Relay VCC to **5 V (VIN)**, GND to GND, IN to GPIO26. Most blue relay boards switch on when IN is LOW: keep `RELAY_ACTIVE_LOW 1`. For a board that switches on when IN is HIGH, set it to 0 and add a **10 kΩ pull-down** on IN. |
| Pump or valve (through the relay contacts) | — | — | **Own supply**, e.g. 12 V DC for a 12 V pump. Never power the pump from the ESP32. Put a **flyback diode** (1N4007, stripe to +) across a DC pump or solenoid. Mains (230 V) pumps only through a properly rated, enclosed relay or contactor, wired by someone qualified. |
| Status LED | **GPIO2** | The built-in blue LED on most DevKits. | Steady = pump on, off = pump off, 1 blink a second = no Wi-Fi or Firebase, 4 blinks a second = sensor fault. |
| ESP32 power | 5 V on VIN (or USB) | — | 5 V, at least 1 A, from a buck converter if running from the 12 V pump supply. **Join the grounds** of the ESP32, sensors and relay board. |

Pins to avoid on this board: GPIO 0, 2 (already the LED), 5, 12, 15 (boot
strapping), 1 and 3 (USB serial), 6 to 11 (flash), and every ADC2 pin for
analog readings while Wi-Fi is on.

## Setting up a unit

1. **Device account.** In the Firebase console, Authentication, Users, Add
   user: an email and password only for this unit (for example
   `unit1@<your domain>`). Copy its **User UID**.
2. **Let it in.** In Realtime Database, add `members/<that UID> = true`. The
   rules (`firebase/database.rules.json`) only let members read and write, and
   no one can add themselves, so this is done in the console. Email/Password
   sign-in must be switched on in Authentication, Sign-in method.
3. **Secrets.** Copy `src/secrets.example.h` to `src/secrets.h` and fill in the
   Wi-Fi name and password, the web API key (the one in `index.html`), the
   device email and password, and the alert settings below. `secrets.h` is in
   `.gitignore`.
4. **Build and flash** with PlatformIO (VS Code extension, or
   `pip install platformio`):
   `pio run -d firmware -t upload` then `pio device monitor -d firmware`.
   Type `status` in the monitor to see readings, Wi-Fi and Firebase state.
5. **Calibrate the soil sensor** in the field's own soil. The default numbers
   are typical but not accurate for your soil, and the unit reports
   `calibrated: false` in `device/esp32` until you do this:
   - Push the sensor into dry soil and type `cal dry 5` (or that soil's real
     moisture if you measured it).
   - Water the soil until it is fully wet, wait 10 minutes, type
     `cal wet 45` (or the measured value).
   - `cal reset` goes back to the defaults.
6. **Check alerts** with `alert test` (see "Phone alerts" for the phone side).

Serial commands: `status`, `pump on`, `pump off`, `pump auto`,
`cal dry <percent>`, `cal wet <percent>`, `cal reset`, `decision forest`,
`decision rule`, `alert test`, `reboot`.

## How it decides

Every 60 seconds it takes 15 soil readings and uses the median. It uses only:
soil moisture, the crop and its growth stage, the soil type and its water
capacity (field capacity and wilting point from the app's `config`), and the
sensor-fault state. Temperature and humidity are read and shown, and are used
by the Random Forest when present. There is no rain sensor and no water tank.
Plot area and location are for analysis in the apps only.

- **Dry limit** (same formula as the apps): `FC − p × (FC − WP)`, with `p`
  from the crop (0.75 × p in a sensitive growth stage). Tomato on loam: 19.8 %.
- **Auto, rule:** pump on at or below the dry limit, off at field capacity.
- **Auto, Random Forest (default):** the forest also looks at how fast the
  soil is drying (the slope over the last 30 minutes) and may start up to
  2 points early if it expects the dry limit within 30 minutes. It can never
  start more than 2 points above the dry limit, and it always starts at
  1 point below it, so it cannot leave the crop dry. Switch with
  `decision rule`.
- **Maximum run time** (`maxRunMin` in `config`, 30 min by default): the pump
  stops and an alert is written, in Auto and Manual.
- **Manual:** app buttons. Auto comes back with the Auto button.

### The Random Forest, honestly

There is no field data yet, so the forest is trained on **simulated** plots
(`rf/train_rf.py`: 600 plots, three soils, three crops, 3 days each, with
sensor noise, weather-driven drying and irrigation). The label is "the soil
reaches the dry limit within 30 minutes". On held-out simulated plots:

| | Accuracy | Precision | Recall | F1 |
|---|---|---|---|---|
| Random Forest (15 trees, depth 6) | 93.1 % | 86.4 % | 85.8 % | 86.1 % |
| Plain dry-limit rule | 89.4 % | 95.3 % | 60.2 % | 73.8 % |

These are results on simulated data and must be described that way in the
report. The forest takes about 28 KB of flash and runs in well under a
millisecond. The firmware's C++ forest gives the same answer as scikit-learn
on all 3000 test rows (checked in the PC tests). Once the unit has logged real
data (`sensors/history` and `pump/runs`), retrain with that data: the script
is the place to change.

## Sensor faults

| Fault | When | What the unit does |
|---|---|---|
| Out of range | A reading below 0 % or above 100 % | Ignores it (not shown as the latest reading), writes an alert. |
| No valid reading | 3 cycles in a row without a good reading (unplugged, shorted, out of range) | Stops the pump, alert. |
| Stuck | Moisture moves less than 0.5 points in 30 min while the pump is on | Stops the pump, alert, and keeps it stopped until the reading moves again or someone presses a pump button. |

## Differences from the apps' simulator

The unit follows the simulator in `flutter_app/lib/data/farm.dart` and
`index.html` (same paths, alert texts, record numbers and rings), with these
safety changes for real hardware:

- After a stuck-sensor fault the pump stays off (the simulator would restart it
  the next minute and stop it again).
- After the maximum run time in Auto, it waits 30 minutes before Auto may start
  the pump again.
- Out-of-range readings count as "no valid reading", so 3 of them in a row stop
  the pump; they are not written as the latest reading.
- A pump command older than 10 minutes (pressed while the unit was offline) is
  removed and not acted on.
- New reason "drying fast" in the "Pump ON" alert when the forest starts early.

## Phone alerts (ntfy)

Alerts go to the farmer's phone as notifications through
[ntfy](https://ntfy.sh): free, open source (Apache 2.0 / GPLv2), no account
and no SMS charges. The unit posts each alert over Wi-Fi; the phone shows it
through the free ntfy app.

1. Install the **ntfy** app on each phone that should get alerts (Android:
   F-Droid or Play Store; iPhone: App Store).
2. Make up a long, hard-to-guess topic name, for example `farm-b18-` followed
   by 12 or more random letters and digits that you choose. On the public
   server, anyone who knows the name can read the alerts, so treat it like a
   password.
3. In the app, tap **Subscribe to topic**, type that name and keep the server
   `ntfy.sh`.
4. Put the same name in `NTFY_TOPIC` in `secrets.h`, flash, and type
   `alert test` in the serial monitor.

The public server ntfy.sh is free (its limit is 250 messages a day; the unit
sends at most 15). To keep everything on the team's own machine, run the ntfy
server yourself (`ntfy serve`, a single open-source program) and set
`NTFY_SERVER` to its address, for example `http://192.168.1.20` on the farm's
network; for a protected topic create an access token with `ntfy token` and
put it in `NTFY_TOKEN`.

Each alert has the farm name as its title, the message in the chosen
language, and a priority: sensor faults and maximum-run stops are **high**
(louder on the phone), the daily summary is **low**.

Events sent by default: irrigation started, irrigation done, sensor fault and
when it clears, maximum run time, and a daily summary at 19:00 (IST). App
button presses are not sent (the farmer pressed them). Limits: one alert per
kind every 20 minutes, 12 a day plus 3 kept for faults. Failed sends are tried
again 5 times (60 s, doubling); a refused token is not retried. Long numbers
are hidden in the error text the unit writes to Firebase. Language: `ALERT_LANG` in `config.h` (`en`, `hi`,
`mr`). Sentences that the apps already show use the apps' reviewed Hindi and
Marathi; new sentences are marked `NEW` in `src/net/messages.cpp` and need a
native speaker's check.

## Cost and licences

Nothing here needs money. The firmware and its tools are open source:
Arduino core for ESP32 (LGPL 2.1), Adafruit DHT and Unified Sensor libraries
(MIT, Apache 2.0), PlatformIO (Apache 2.0), ntfy (Apache 2.0 / GPLv2), and
scikit-learn and NumPy for training (BSD). Firebase, which the apps were
already built on, is a free Google service on its Spark plan but is not open
source; one field unit's traffic should stay well inside the free limits
(my estimate, not measured).

## Scaling to more units

- One unit per database today: the apps read `sensors/latest`, `pump/...` at
  the root. Every path is built from `FIREBASE_BASE_PATH`, so a unit can write
  under `farms/unit-01/...`, but the database rules and both apps must be
  changed to read per-unit paths first. Until then do not set it.
- Each unit should have its own device account, so one can be removed without
  touching the others.
- Network use is small: one write every 15 s (all paths in one request), one
  command check every 3 s, config every 60 s; the HTTPS connection is kept
  open. Records waiting for the network are kept in RAM (4 hours of history)
  and written when it is back.
- The loop makes one network request at a time and checks the maximum run time
  before each one; a 60 s watchdog restarts the unit if it hangs, with the relay
  OFF. On a very bad network one request can take up to about 12 s, so the
  maximum run time can be passed by that much.

## What was tested, and what was not

Tested on a PC (all pass, also in GitHub Actions):

- 34 tests, 564 checks: the decision rule, Random Forest (matches
  scikit-learn), fault detection, maximum run time, app commands, record
  numbers, alert texts against the apps' translation patterns, Firebase
  sign-in and token refresh, the database writes, command handling, and the
  ntfy alert requests (including Hindi and Marathi text), limits and retries. Also run with AddressSanitizer
  and UBSan.
- 5 tests against the local Firebase Auth and Database emulators with
  `firebase/database.rules.json`: a member device reads `config` and writes
  every path, app commands are taken once, the rules refuse a bad command and
  any access by a non-member, token refresh works.
- The firmware compiles for the ESP32 in GitHub Actions (`ESP32 firmware`
  workflow) with no compiler warnings: 694 KB of 1.9 MB flash (35 %) and
  40 KB of 320 KB RAM used at start.

Not tested (needs the hardware or real accounts):

- Real sensors, relay and pump; the soil calibration in real soil.
- Running on an actual ESP32 board: Wi-Fi reconnects, HTTPS to the real
  Firebase, the watchdog, flash storage.
- Delivery through a real ntfy server to a phone. The request follows ntfy's
  documentation for JSON publishing; `alert test` checks it on the real unit.
- The Random Forest on real field data.
