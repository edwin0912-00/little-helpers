# Components and acknowledgments

Catalog by [Edwin Novak](https://github.com/edwin0912-00). The catalog grants no additional rights to the listed projects.

Each project has its own terms. There is no single MIT license for this collection. Where a project has no license for original code, no additional reuse license is granted here.

## tinyBrain

Thanks to the authors of [KeyType](https://github.com/johnbean393/KeyType), [TabType](https://github.com/nilava/TabType), [Sombra](https://github.com/andlsac/Sombra), [Pretype](https://github.com/nikiomori/Pretype) and [Inkling](https://github.com/dafuct/Inkling-macOS). Their MIT notices are preserved in [Licenses](https://github.com/edwin0912-00/tinyBrain-macOS/tree/main/Licenses).

The trailing-text filter through commit `8d45edb` derived from [Cotabby](https://github.com/FuJacob/cotabby) under [AGPL-3.0](https://github.com/edwin0912-00/tinyBrain-macOS/blob/main/Licenses/Cotabby-AGPL-3.0.txt). The current implementation uses Foundation. The [component record](https://github.com/edwin0912-00/tinyBrain-macOS/blob/main/COMPONENTS.md) maps changes to upstream commits. Keep those obligations in mind before distributing a combined app or running a modified version as a network service. SQLite is public domain. Apple supplies the system frameworks.

## tinyVoice

The [package lock](https://github.com/edwin0912-00/tinyVoice-macOS/blob/main/Package.resolved) identifies exact revisions. [Upstream license files](https://github.com/edwin0912-00/tinyVoice-macOS/tree/main/Notices) were retrieved at those revisions.

| Maintainer | Component | Terms |
| --- | --- | --- |
| FluidInference | FluidAudio | Apache-2.0 |
| Argmax | WhisperKit, legacy dependency | MIT |
| Sparkle contributors | Sparkle updater | [MIT and component-specific notices](https://github.com/edwin0912-00/tinyVoice-macOS/blob/main/Notices/sparkle.txt) |
| Apple Swift contributors | Argument Parser, ASN.1, Collections, Crypto | Apache-2.0 with the exceptions stated in each notice |
| Hugging Face | Swift Jinja and Swift Transformers | Apache-2.0 |
| YaoYuan | yyjson | MIT |

The packaged application can also use NVIDIA Parakeet TDT v3 converted by FluidInference (CC BY 4.0), Daily Smart Turn (BSD-2-Clause) and Silero VAD (MIT). The tinyVoice repository includes Smart Turn and Silero VAD with notices. The Parakeet model is downloaded separately. Review any external transcription service before sending private audio. The code includes optional network paths.

## Other helpers

tinyBell’s rules and the tinyTV Kids schedule use Foundation. The tinySearch client uses Apple’s SwiftUI and AppKit. For minisTV, see the [P2P library, FFmpeg and Eclipse Paho credits](https://github.com/edwin0912-00/minisTV-iPhone/blob/main/docs/SOURCES.md). These runtimes are supplied separately.

See [tinyTV credits](https://github.com/edwin0912-00/tinyTV/blob/main/CREDITS.md) and [tinyLight credits](https://github.com/edwin0912-00/tinyLight/blob/main/THIRD_PARTY.md) for the standalone apps.
