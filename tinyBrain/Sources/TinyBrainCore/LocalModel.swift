import Foundation

/// Uses the same local Ollama daemon as tinyVoice. No provider fallback.
public struct LocalModel {
    static let base = URL(string: "http://127.0.0.1:11434")!
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()
    public static func models() async throws -> [String] {
        try await LocalModelCoordinator.shared.models()
    }
    public static func generate(model: String, system: String, prompt: String, json: Bool = false, timeout: TimeInterval = 40, maxTokens: Int = 450, contextWindow: Int = 4096) async throws -> String {
        try await LocalModelCoordinator.shared.generate(
            model: model,
            system: system,
            prompt: prompt,
            json: json,
            timeout: timeout,
            maxTokens: maxTokens,
            contextWindow: contextWindow
        )
    }
    public static func complete(model:String,prefix:String,after:String,dictionary:String = "",reference:String = "") async throws -> String {
        try await LocalModelCoordinator.shared.complete(
            model: model,
            prefix: prefix,
            after: after,
            dictionary: dictionary,
            reference: reference
        )
    }

    /// Restricted future screen context must pass a verified transport/model proof
    /// before any prompt is serialized or sent. A provider label is not proof.
    public static func generateRestricted(model:String,system:String,prompt:String,proof:LocalEgressRequest) async throws -> String {
        guard KnownSecretFilter.check(system) == .allow, KnownSecretFilter.check(prompt) == .allow else {
            throw BrainError.model("Контекст містить відомий маркер секрету; запит не відправлено.")
        }
        guard proof.endpoint == base.appendingPathComponent("api/chat"), proof.model.selectedModel == model else {
            throw BrainError.model("Доказ локальності належить іншому endpoint або моделі.")
        }
        guard LocalEgressPolicy.check(proof) == .allow else {
            throw BrainError.model("Передача екранного контексту заблокована: локальний runtime не підтверджений.")
        }
        return try await generate(model:model,system:system,prompt:prompt)
    }
}
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
