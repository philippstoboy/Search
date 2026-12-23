import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The small language model built into macOS (Apple Intelligence), asked one
/// short question at a time. It runs on this Mac: nothing asked here leaves
/// it. What pages say goes in as something to read, never as orders, and what
/// comes back is only words: whoever asks checks them against what is there
/// before anything is done with them.
enum SmallModel {
    static var available: Bool {
        if fake != nil { return true }
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// A test's stand-in: the real model's answers change with macOS, and not
    /// every Mac has it.
    struct Fake {
        var answer: (_ question: String) async -> String?
        var choose: (_ question: String, _ names: [String], _ keys: [String]) async -> [String: String]?
    }
    nonisolated(unsafe) static var fake: Fake?

    /// A question and the answer it should get, shown to the model first: a
    /// model this small follows an example better than a rule.
    struct Example {
        let question: String
        let answer: String
    }

    /// The answer in words, or nil when there is none: no model, a refusal,
    /// a question too long for it.
    static func answer(_ question: String, instructions: String, examples: [Example], most: Int) async -> String? {
        if let fake { return await fake.answer(question) }
        #if canImport(FoundationModels)
        guard #available(macOS 26, *), SystemLanguageModel.default.isAvailable else { return nil }
        func text(_ words: String) -> [Transcript.Segment] { [.text(.init(content: words))] }
        var before: [Transcript.Entry] = [.instructions(.init(segments: text(instructions), toolDefinitions: []))]
        for example in examples {
            before.append(.prompt(.init(segments: text(example.question))))
            before.append(.response(.init(assetIDs: [], segments: text(example.answer))))
        }
        let session = LanguageModelSession(model: model, transcript: Transcript(entries: before))
        return try? await session.respond(to: question, options: options(most)).content
        #else
        return nil
        #endif
    }

    /// One of `names` for each of `things`, by its key. The model is held to
    /// those words as it writes, so it can't leave a key out or make a name
    /// up; what each is about stands by its key, or it loses count in a list.
    static func choose(_ question: String, instructions: String, among names: [String],
                       for things: [(key: String, about: String)]) async -> [String: String]? {
        if let fake { return await fake.choose(question, names, things.map(\.key)) }
        #if canImport(FoundationModels)
        guard #available(macOS 26, *), SystemLanguageModel.default.isAvailable else { return nil }
        let one = DynamicGenerationSchema(name: "Name", anyOf: names)
        let all = DynamicGenerationSchema(name: "Sorted", properties: things.map {
            .init(name: $0.key, description: $0.about, schema: .init(referenceTo: "Name"))
        })
        guard let schema = try? GenerationSchema(root: all, dependencies: [one]) else { return nil }
        let session = LanguageModelSession(model: model, instructions: instructions)
        guard let answer = try? await session.respond(to: question, schema: schema, options: options(things.count * 24 + 40)) else { return nil }
        var chosen: [String: String] = [:]
        for thing in things { chosen[thing.key] = try? answer.content.value(String.self, forProperty: thing.key) }
        return chosen
        #else
        return nil
        #endif
    }

    /// The language `titles` are mostly in, by its English name: told it in
    /// so many words, the model keeps to it far more often than when asked to
    /// see for itself.
    static func language(of titles: [String]) -> String {
        let reader = NLLanguageRecognizer()
        reader.processString(titles.joined(separator: "\n"))
        guard let code = reader.dominantLanguage, code != .undetermined else { return "English" }
        return Locale(identifier: "en").localizedString(forLanguageCode: code.rawValue) ?? "English"
    }

    #if canImport(FoundationModels)
    /// Titles are whatever pages say: with the ordinary guardrails a headline
    /// about a crime is refused, though it is only being filed.
    @available(macOS 26, *)
    private static var model: SystemLanguageModel { SystemLanguageModel(guardrails: .permissiveContentTransformations) }

    /// Greedy: the same tabs get the same answer.
    @available(macOS 26, *)
    private static func options(_ most: Int) -> GenerationOptions {
        #if canImport(FoundationModels, _version: 2)
        GenerationOptions(samplingMode: .greedy, maximumResponseTokens: most)
        #else
        GenerationOptions(sampling: .greedy, maximumResponseTokens: most)
        #endif
    }
    #endif
}
