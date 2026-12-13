# SteamTimer

Self-control Steam limiter. Fully automatic — nothing to start or type,
just play and it tracks. Day resets at **00:00 UTC-05**. Survives reboot.
After the budget is used, kills Steam + games and keeps enforcing until 00:00.

Every rule runs on a fixed **UTC-05** clock: day and week resets, play
windows and the times shown in the app. The PC's time zone does not matter.

## Rules (hard-coded in `windows/Shared/Limits.cs` and `linux/crates/core/src/limits.rs`, info-only in the UI)

- **Daily budget:** Mon–Fri **1h30m**, Sat **2h30m**, Sun **4h**.
  Up to **30m** of unused budget carries over to the next day.
- **Borrow from tomorrow:** button takes **10m** off tomorrow for up to
  **+9m30s today** (95% on the 1st press, −7pp, −8pp, −9pp... each further press, 0.1%
  floor). One click, no confirm. Repeatable, capped so tomorrow never drops
  below zero. **Unavailable on Sundays.** The button heats toward red as
  effectiveness drops. Pressing mid-session extends the current session by the
  gained amount (the 2h session max still applies). Yesterday's debt shows as
  "− advance" in the Today line; cooldowns still apply.
- **Sessions:** each session can use up to **2h** of the day's budget.
  A session starts the moment Steam is seen and ends when Steam closes
  (or the 2h max / budget hits).
- **Cooldown:** after *every* session, Steam is blocked for that session's
  length **rounded up to 5 minutes** (e.g. 1h12m played → 1h15m cooldown).
- **Dota 2** is playable Monday, Wednesday, Friday, Saturday, and Sunday.
  It is blocked all day Tuesday and Thursday. Weekdays start with zero Dota
  time on Monday. Workouts earn 3.3 seconds of Dota time per workout second,
  with no credit cap. At 00:00 Saturday, the weekend budget starts with 4h
  plus any unused weekday credit. Weekend workouts add to the weekend budget.
  Unused credit expires at 00:00 Monday. Dota play uses the active Dota budget
  and the daily Steam budget. A Dota-only lockout leaves other games available.
- **Play hours:** Mon–Fri Steam may only run **05:30–06:15** and **20:15–22:00**.
  Outside those windows Steam + games are closed/blocked and nothing accrues.
  **Sat/Sun have no time restriction** (budget/cooldown/Dota rules still apply).

## Use (Linux — Rust + GTK4 / libadwaita)

1. Install a current stable Rust toolchain, pkg-config, GTK 4.14+ and libadwaita 1.5+ with development files. The desktop app uses your session D-Bus. On Ubuntu 24.04 or newer the native packages are `pkg-config libgtk-4-dev libadwaita-1-dev librsvg2-common`.
2. Run `./linux/setup/install.sh` from the repository root as the account that plays Steam. It builds once, uses sudo to install the binaries, sets up the `steamtimer` group, and starts a systemd daemon and five-minute watchdog. The daemon monitors only the configured account.
3. Log out and back in once for group access to `/run/steamtimer/steamtimer.sock`. The app starts hidden on login. On Sway, add `exec steamtimer --hidden` if your session doesn't run XDG autostart entries.
4. Open **Steam Timer** from the app launcher, run `steamtimer`, or click the tray clock or its **Open** menu item. These all reuse one window per desktop D-Bus session. Closing the window or pressing **Ctrl+W** hides it. Repeated `--hidden` launches leave it hidden.
5. The icon requires a StatusNotifierItem tray host, such as Waybar's tray module or the GNOME AppIndicator extension. The launcher works without a tray. **Quit tray & notifications** exits the app. The daemon keeps enforcing limits. Run `steamtimer status --waybar` for a Waybar custom module.
6. Uninstall with `./linux/setup/uninstall.sh`. Usage history in `/var/lib/steamtimer` is retained.

## Use (Windows)

1. Install the .NET 10 SDK and .NET 10 Desktop Runtime on Windows.
2. Open PowerShell **as Administrator** from the Windows account that will use
   the tray, go to this repository, and run `./windows/Setup/install.ps1`. The installer
   grants that account access to the service's named pipe.
3. Open **Steam Timer** from Start to see budget / session / cooldown / Dota.
   The tray icon quietly shows remaining time. 15 min before the budget,
   session, weekday play window or Dota allowance ends: warning.
   When a check detects the daily budget is exhausted, Steam is closed and blocked until 00:00.
   Closing the window does NOT stop the timer.

## How it works

- `linux/` — Rust workspace (`steamtimer-core`, `steamtimerd` systemd root daemon over `/run/steamtimer/steamtimer.sock` with `/proc` + Flatpak cgroup detection/enforcement, and `steamtimer` GTK4/libadwaita GUI + D-Bus notifications + StatusNotifierItem tray + CLI).
- `windows/Service/` — Windows Service as LocalSystem. Owns state
  (`C:\ProgramData\SteamTimer\state.json`) and checks and enforces play limits at
  startup and every minute thereafter. A separate worker syncs workouts at startup and
  every 15 minutes, then calculates credit locally. Failed syncs preserve cached
  credit. The workout archive keeps 90 days of records and a backup copy.
  The app connects over the `steamtimer` named pipe. Open **Workout sync**
  in the app to configure the receiver and run a sync on demand.
  [Workout sync setup](WORKOUT_PIPELINE.md#local-sync-and-retention)
- `windows/App/` — WinUI 3 Fluent window + quiet WinForms tray (`NotifyIcon` tooltip = countdown,
  balloons only for warnings/kill/cooldown/Dota).
- `windows/Shared/` — `Limits` (2h session max, len-based cooldown, 30m carryover,
  weekday and weekend Dota budgets), `PolicyClock` (fixed UTC-05),
  `LogicalDay` (00:00 reset), pipe DTOs.

## Dev

Linux (Rust):

```sh
cd linux
cargo test --workspace --locked
cargo build --workspace --release --locked
bash tests/daemon.sh
# Virtual display and private D-Bus session (requires Xvfb, xauth, xdotool, busctl and gio)
xvfb-run -a dbus-run-session -- bash tests/desktop.sh
```

Windows (.NET):
Install .NET 11 SDK to build the complete solution (WorkoutService targets .NET 11;
App/Service/Shared target .NET 10). The WinUI app requires Windows to build and run. The service also requires Windows to run.

```sh
dotnet build windows/SteamTimer.slnx -c Release
dotnet test windows/Tests/Tests.csproj -c Release --no-build
pwsh -NoProfile -File windows/Tests/VerifySetup.ps1
```

On Linux or macOS, build `windows/Tests/Tests.csproj` instead of the full solution before running the tests. The WinUI app uses the self-contained Windows App SDK and targets Windows 10 version 1809 or later.

The tests run the production timer engine with a simulated clock/process list,
and exercise raw capture, authorization, credit-client failures and caching. CI runs
builds, tests, and setup-script checks on Linux and Windows. See `REVIEW.md` for
fixes and remaining Windows runtime checks.

`WorkoutService/` receives workouts from **Simple Health → Health Connect →
Health Connect Webhook**. `POST /api/capture` saves uploads for inspection.
[WORKOUT_PIPELINE.md](WORKOUT_PIPELINE.md) covers phone setup, the observed
workout fields, PC acknowledgements, and server retention.
The PC calculates credit from its deduplicated archive for the current logical
week. Fresh state starts at zero.

## Notes / limits

- Self-control grade: you are Admin, so you *could* `sc stop SteamTimer` or
  delete state. It just makes it annoying by accident, which is the point.
- Steam + child processes are killed (client, helpers, overlay, launched games).
  Dota lockouts kill only `dota2` processes.
- The service logs observed Steam child games (exe name + path + time) in
  state for future precise per-game tracking.
- Uninstall on Windows with `windows/Setup/uninstall.ps1` as admin (or `./linux/setup/uninstall.sh` on Linux); usage history is retained.
- State writes retain a backup. A corrupt primary is recovered from that backup;
  if both are invalid, service startup fails instead of silently clearing usage.
