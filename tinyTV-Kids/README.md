# tinyTV Kids

A film can fit within the daily allowance and still run past bedtime. The schedule checks both conditions. A Friday evening follows the next morning’s weekend rules.

![Bedtime screen telling the viewer that films return at 07:00](demo/bedtime.png)

The screenshot shows the companion app with a simulated 21:05 bedtime response. The public edition is the scheduling logic. [Compare eight sample times](demo/schedule-output.png).

## When to use it

- **Weekday vs. weekend viewing windows**: calculate `locked` (`""`, `"sleep"`, or `"limit"`), remaining minutes, and pre-cutoff warnings (`<= 5 min` before daily limit, `<= 10 min` before bedtime).
- **School-night rollover**: Friday evening uses tomorrow's (Saturday) bedtime so kids are not locked out early on a non-school night, while Saturday morning still respects weekend wake time.
- **Input sanitization**: `Schedule.clean(_:)` clamps daily limits to `0...1440`, validates `HH:MM` boundaries, and rejects malformed rules without mutating existing state.

## Included here

- Included: [`Schedule.swift`](Schedule.swift) (`Foundation` only, zero external dependencies).
- Excluded: media catalogs, streaming providers, and TV playback UI.

## Run a quick check

```sh
swiftc -parse-as-library tinyTV-Kids/Schedule.swift tinyTV-Kids/demo/Example.swift -o /tmp/kids-schedule
/tmp/kids-schedule
```
