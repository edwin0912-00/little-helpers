# tinyBell

Send a reminder to the family Mac, ring it from a phone, or check whether a routine is due before a break.

<p align="center"><img src="demo/phone.png" width="270" alt="Phone controls for a reminder, brightness, volume and an intercom call"></p>

The [phone controls](phone) are shown with a simulated device. The client needs a compatible home service for commands. The public Swift package contains the rules that decide which actions are due. [See the 232-test run](demo/test-output.png).

## When to use it

- **Routine and chore gating**: distinguish currently due routines from future scheduled items before unlocking leisure time (`Routine.swift`, `RoutineStore.swift`).
- **Schedule and lock precedence**: enforce that parent locks outrank dismissible messages and sync cleanly with daemon snapshots (`OverlayState.swift`, `Schedule.swift`, `PolicyStore.swift`).
- **Intercom and consent state machines**: keep microphones closed during ringing until explicitly accepted with push-to-talk, and validate video consent transitions (`IntercomSession.swift`, `FamilyMessages.swift`, `RelayRules.swift`).
- **Study assignments and perimeter rules**: track assignment windows, power clamping, edge docking, and WebSocket/HTTP framing (`StudyAssignment.swift`, `Perimeter.swift`, `EdgeDock.swift`, `HTTP.swift`).

## Included here

- Included: `Package.swift`, `Sources/TinyBellCore/` (19 Swift modules), and `Tests/TinyBellCoreTests/` (13 test files, 232 unit tests).
- Excluded: macOS/iOS app shells, family accounts, credentials, and device management services.

## Run tests locally

```sh
swift test --package-path tinyBell
```
