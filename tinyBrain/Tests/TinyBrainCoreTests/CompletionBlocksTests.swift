import XCTest
@testable import TinyBrainCore

@MainActor
final class CompletionBlocksTests: XCTestCase {
    func testDictionaryCanonicalPrefixAndExactAliasWin() {
        let blocks = CompletionBlocks()
        let entries = [DictionaryEntry(term: "tinyVoice", aliases: ["tv", "tiny voice"])]

        XCTAssertEqual(
            blocks.suggest(prefix: "Open tinyV", after: "", dictionary: entries),
            CompletionSuggestion(text: "oice", origin: "dictionary")
        )
        XCTAssertEqual(
            blocks.suggest(prefix: "Open tiny voice", after: "", dictionary: entries),
            CompletionSuggestion(text: "tinyVoice", origin: "dictionary", replaceCharacters: 10)
        )
        XCTAssertNotEqual(
            blocks.suggest(prefix: "Open tvx", after: "", dictionary: entries)?.origin,
            "dictionary"
        )
    }

    func testAmbiguousAliasAndKnownCanonicalSuppressFallbacks() {
        let blocks = CompletionBlocks()
        let entries = [
            DictionaryEntry(term: "Alpha", aliases: ["shared"]),
            DictionaryEntry(term: "Beta", aliases: ["shared"]),
            DictionaryEntry(term: "tinyVoice", aliases: ["tv"])
        ]

        XCTAssertNil(blocks.suggest(prefix: "Use shared", after: "", dictionary: entries))
        XCTAssertNil(blocks.suggest(prefix: "Use tinyVoice", after: "", dictionary: entries))
    }

    func testEmojiAliasUsesOneAcceptedCharacter() {
        let blocks = CompletionBlocks()
        let entries = [DictionaryEntry(term: "усмішка", aliases: ["😀"])]
        XCTAssertEqual(
            blocks.suggest(prefix: "Реакція 😀", after: "", dictionary: entries),
            CompletionSuggestion(text: "усмішка", origin: "dictionary", replaceCharacters: 1)
        )
    }

    func testRepeatedEnglishAndUkrainianPhrasesAreRemembered() {
        let blocks = CompletionBlocks()
        blocks.rebuild(records: [
            record("please send the final report please send the final version"),
            record("ми погодили цей план ми погодили цей план")
        ])

        XCTAssertEqual(
            blocks.suggest(prefix: "please send the ", after: "", dictionary: [])?.text,
            "final"
        )
        XCTAssertEqual(
            blocks.suggest(prefix: "ми погодили цей ", after: "", dictionary: [])?.text,
            "план"
        )
    }

    func testModelOutputIsPlainConservativeAndDoesNotDuplicateSuffix() {
        XCTAssertEqual(
            CompletionBlocks.normalizeModelOutput("implementation details", prefix: "Need impl", after: ""),
            "ementation details"
        )
        XCTAssertNil(
            CompletionBlocks.normalizeModelOutput("another direction", prefix: "Need impl", after: "")
        )
        XCTAssertEqual(
            CompletionBlocks.normalizeModelOutput("доповнювати текст", prefix: "Локальні моделі допомагають ", after: ""),
            "доповнювати текст"
        )
        XCTAssertEqual(
            CompletionBlocks.normalizeModelOutput("\"готово\"\nexplanation", prefix: "Рішення: ", after: ""),
            "готово"
        )
        XCTAssertNil(
            CompletionBlocks.normalizeModelOutput("release today", prefix: "Ship ", after: "Release today")
        )
        XCTAssertNil(
            CompletionBlocks.normalizeModelOutput("- generated bullet", prefix: "List: ", after: "")
        )
    }

    func testNextWordPreservesUnicodeAndSeparatesPunctuation() {
        var remaining = " 👋 привіт, world"
        var rebuilt = ""
        var steps = 0
        while !remaining.isEmpty {
            let next = CompletionBlocks.nextWord(remaining)
            XCTAssertFalse(next.head.isEmpty)
            rebuilt += next.head
            remaining = next.rest
            steps += 1
            XCTAssertLessThan(steps, 20)
        }
        XCTAssertEqual(rebuilt, " 👋 привіт, world")

        let word = CompletionBlocks.nextWord("слово, далі")
        XCTAssertEqual(word.head, "слово")
        XCTAssertEqual(word.rest, ", далі")
    }

    func testModelDoesNotRepeatTheTypedSentenceEnding() {
        XCTAssertEqual(CompletionBlocks.normalizeModelOutput("I will send the notes today.",prefix:"Thanks for the meeting, I will ",after:""),"send the notes today.")
        XCTAssertEqual(CompletionBlocks.normalizeModelOutput("ми погодили наступні кроки",prefix:"Учора ми погодили ",after:""),"наступні кроки")
    }

    func testUTF16ChunksKeepEmojiWholeAndGuardZeroSize() {
        let units = Array("A😀Б".utf16)
        let chunks = CompletionBlocks.utf16Chunks(units, chunkSize: 0)
        XCTAssertEqual(chunks.flatMap { $0 }, units)
        XCTAssertFalse(chunks.dropLast().contains(where: {
            guard let last = $0.last else { return false }
            return (0xD800...0xDBFF).contains(last)
        }))
    }

    private func record(_ body: String) -> MemoryRecord {
        MemoryRecord(title: "Test", body: body, kind: .note, sourcePath: "/test", sourceID: body)
    }
}
