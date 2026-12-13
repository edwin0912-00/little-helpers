# tinyBrain

Find a phrase from a meeting, turn it into a note and preview a reply before inserting it. The library indexes its records locally with SQLite FTS5.

<p align="center"><img src="demo/native-panel.png" width="390" alt="The native tinyBrain menu with note search, shortcuts and recent entries"></p>

The SwiftUI menu was rendered with sample records and background services disabled. [View the empty library](demo/menubar-panel.png).

## When to use it

- **Search local notes, meetings, and dictations**: index transcripts and plain-text notes in SQLite FTS5 (`BrainStore.swift`) and verify literal evidence quotes before displaying answers (`EvidenceQuotes.swift`).
- **Inline writing preview before insertion**: preview a single word or phrase continuation under the cursor (`AutocompleteController.swift`, `CompletionBlocks.swift`) and filter duplicate trailing text before pasting.
- **Explicit external-review gate**: require source selection and reject detected secret patterns before any payload can leave local storage (`MenuPanelTests.swift`, `PrivacyPolicy.swift`).

## Test verification

![tinyBrain swift test output showing 361 reported tests including 11 skipped, with 0 failures](demo/test-output.png)

*Real `swift test --package-path tinyBrain` output (`TinyBrainCoreTests`: 233 executed, 11 skipped, 0 failures; `TinyBrainAppTests`: 128 executed, 0 failures).*

## Source and licenses

- Included: `Package.swift`, `Sources/TinyBrainCore/`, `Sources/TinyBrain/`, `Tests/`, `Resources/`, [`COMPONENTS.md`](COMPONENTS.md), and donor notices in [`Licenses/`](Licenses/).
- License note: includes an AGPL-3.0 component derived from Cotabby (`CompletionBlocks.duplicatesTrailingText`) alongside MIT donor components; see [`COMPONENTS.md`](COMPONENTS.md) and [`../CREDITS.md`](../CREDITS.md).

## Build and test locally

```sh
swift build --package-path tinyBrain
swift test --package-path tinyBrain
```
