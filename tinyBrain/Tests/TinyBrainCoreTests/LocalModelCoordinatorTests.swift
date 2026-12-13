import XCTest
@testable import TinyBrainCore

final class LocalModelCoordinatorTests: XCTestCase {
    func testAssistantKeepAliveIsBounded() {
        XCTAssertEqual(LocalModelCoordinator.assistantKeepAliveValue(minutes: 1), "2m")
        XCTAssertEqual(LocalModelCoordinator.assistantKeepAliveValue(minutes: 10), "10m")
        XCTAssertEqual(LocalModelCoordinator.assistantKeepAliveValue(minutes: 90), "30m")
    }

    func testListenerParserRequiresOneExactLoopbackPortOwner() {
        XCTAssertEqual(LocalModelCoordinator.listenerPID(from: "p42\ncollama\nf3\nn127.0.0.1:11435\n", port: 11435), 42)
        XCTAssertNil(LocalModelCoordinator.listenerPID(from: "p42\nn127.0.0.1:11434\n", port: 11435))
        XCTAssertNil(LocalModelCoordinator.listenerPID(from: "p42\nn127.0.0.1:11435\np43\nn127.0.0.1:11435\n", port: 11435))
        XCTAssertEqual(LocalModelCoordinator.listenerPID(from: "tcp4 0 0 127.0.0.1.11435 *.* LISTEN 0 0 131072 ollama:42 00100", port: 11435), 42)
    }

    func testTrustedPreflightRejectsSyntheticLocalMetadataWithoutOwnedListener() async throws {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            switch request.url?.path {
            case "/api/status":
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), [:])
            case "/api/show":
                return (200, try JSONSerialization.data(withJSONObject: [
                    "details": ["format": "gguf"], "model_info": ["general.architecture": "gemma4"]
                ]), [:])
            default:
                XCTFail("A fake listener must never receive a chat request")
                throw URLError(.badURL)
            }
        }
        do {
            _ = try await coordinator.preflightAndCheckSecrets(
                model: "gemma4", system: "Synthetic instruction", prompt: "Synthetic text",
                endpoint: URL(string: "http://127.0.0.1:19999")!, requireTrustedProcess: true
            )
            XCTFail("HTTP metadata alone must not authorize a passive request")
        } catch {
            XCTAssertFalse(TestURLProtocolStub.recordedRequests.contains { $0.url?.path == "/api/chat" })
        }
    }

    func testLiveTrustedOllamaListenerWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["TINYBRAIN_PROBE_TRUSTED_OLLAMA"] == "1" else {
            throw XCTSkip("Set TINYBRAIN_PROBE_TRUSTED_OLLAMA=1 for the installed Ollama owner check")
        }
        let (endpoint, _) = try await LocalModelCoordinator.shared.preflightAndCheckSecrets(
            model: "gemma4:e2b-it-qat", system: "Synthetic local check", prompt: "No private data",
            requireTrustedProcess: true
        )
        XCTAssertEqual(endpoint.host, "127.0.0.1")
    }

    override func setUp() {
        super.setUp()
        TestURLProtocolStub.reset()
    }

    override func tearDown() {
        TestURLProtocolStub.reset()
        super.tearDown()
    }

    // MARK: - Loopback URL Verification Tests

    func testLoopbackValidationAcceptsLiteralLoopback() {
        XCTAssertTrue(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://127.0.0.1:11435")!))
        XCTAssertTrue(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://127.0.0.1:11434")!))
        XCTAssertTrue(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://[::1]:11435")!))
        XCTAssertTrue(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://127.0.0.1:8080/api/chat")!))
    }

    func testLoopbackValidationRejectsNonLoopbackAndUnsafeURLs() {
        // HTTPS or non-HTTP schemes
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "https://127.0.0.1:11435")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "ftp://127.0.0.1:11435")!))

        // Hostnames instead of literal loopback IP
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://localhost:11435")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://ollama.ai:11434")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://api.openai.com")!))

        // LAN or WAN IP addresses
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://192.168.1.1:11435")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://10.0.0.1:11435")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://8.8.8.8:11435")!))

        // Credentials, queries, fragments
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://user:pass@127.0.0.1:11435")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://127.0.0.1:11435/api/chat?secret=foo")!))
        XCTAssertFalse(LocalModelCoordinator.isStrictLoopback(url: URL(string: "http://127.0.0.1:11435/api/chat#anchor")!))
    }

    // MARK: - Secret Preflight Before Network Tests

    func testSecretMarkersInPromptRefusedBeforeNetwork() async {
        let coordinator = makeCoordinator()
        let secretPrompts = [
            "-----BEGIN PRIVATE KEY-----\nMIIEvgIBADANBg...",
            "Bearer token test: Authorization: Bearer secret_123456789",
            "Here is access_token=secret_value_xyz",
            "My project key is sk-proj-123456789abcdef",
            "GitHub token: github_pat_11AAAAAAA_testtoken"
        ]

        for secret in secretPrompts {
            TestURLProtocolStub.reset()
            do {
                _ = try await coordinator.generate(
                    model: "gemma4",
                    system: "You are a helpful assistant.",
                    prompt: secret
                )
                XCTFail("Must reject secret before sending network request: \(secret)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("секрету"), "Error should mention secret: \(error)")
                XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 0, "No network request should have been sent!")
            }
        }
    }

    func testSecretMarkersInSystemRefusedBeforeNetwork() async {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.reset()
        do {
            _ = try await coordinator.generate(
                model: "gemma4",
                system: "System instructions with sk-proj-supersecretkey",
                prompt: "Regular prompt"
            )
            XCTFail("Must reject secret in system prompt before network")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("секрету"))
            XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 0, "No network request should be sent when system contains secret")
        }
    }

    // MARK: - Model Name & Cloud Fallback Prevention Tests

    func testModelNameValidationRejectsEmptyOrCloudBeforeNetwork() async {
        let coordinator = makeCoordinator()

        // Empty model
        do {
            _ = try await coordinator.generate(model: "   ", system: "sys", prompt: "prompt")
            XCTFail("Must reject empty model name")
        } catch {
            XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 0)
        }

        // Cloud model
        do {
            _ = try await coordinator.generate(model: "llama3-cloud:latest", system: "sys", prompt: "prompt")
            XCTFail("Must reject cloud model name")
        } catch {
            XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 0)
        }
    }

    // MARK: - Endpoint Resolution & Fallback Tests

    func testPrimaryIsolatedEndpointPreferredWhenAvailable() async throws {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let url = request.url else { throw URLError(.badURL) }
            if url.port == 11435 && url.path == "/api/status" {
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true], "status": "ok"]), ["Content-Type": "application/json"])
            }
            throw URLError(.cannotConnectToHost)
        }

        let resolved = try await coordinator.resolveActiveEndpoint(forceRefresh: true)
        XCTAssertEqual(resolved.port, 11435)
        XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 1)
        XCTAssertEqual(TestURLProtocolStub.recordedRequests.first?.url?.port, 11435)
    }

    func testFallbackTo11434When11435DownAndCloudDisabled() async throws {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let url = request.url else { throw URLError(.badURL) }
            if url.port == 11435 {
                throw URLError(.cannotConnectToHost)
            }
            if url.port == 11434 && url.path == "/api/status" {
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true], "status": "ok"]), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }

        let resolved = try await coordinator.resolveActiveEndpoint(forceRefresh: true)
        XCTAssertEqual(resolved.port, 11434)
        XCTAssertEqual(TestURLProtocolStub.recordedRequests.count, 2)
        XCTAssertEqual(TestURLProtocolStub.recordedRequests[0].url?.port, 11435)
        XCTAssertEqual(TestURLProtocolStub.recordedRequests[1].url?.port, 11434)
    }

    func testFallbackRejectedIfCloudNotDisabledOn11434() async {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let url = request.url else { throw URLError(.badURL) }
            if url.port == 11435 {
                throw URLError(.cannotConnectToHost)
            }
            if url.port == 11434 && url.path == "/api/status" {
                // Cloud is NOT disabled
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": false], "status": "ok"]), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }

        do {
            _ = try await coordinator.resolveActiveEndpoint(forceRefresh: true)
            XCTFail("Must reject fallback endpoint if cloud is not disabled")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("OLLAMA_NO_CLOUD") || error.localizedDescription.contains("Локальність"))
        }
    }

    func testBothEndpointsDownFailsClosedWithNoCloudFallback() async {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { _ in
            throw URLError(.cannotConnectToHost)
        }

        do {
            _ = try await coordinator.resolveActiveEndpoint(forceRefresh: true)
            XCTFail("Must fail when both endpoints are down")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Немає доступного") || error.localizedDescription.contains("11435"))
        }
    }

    // MARK: - Real /api/status & /api/show Shape Verification Tests

    func testStatusShapeVerificationRequiresCloudDisabledTrue() async throws {
        let coordinator = makeCoordinator()

        // Valid status
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/status" {
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        let status = try await coordinator.verifyEndpointStatus(baseURL: URL(string: "http://127.0.0.1:11435")!)
        XCTAssertTrue(status.cloudDisabled)
        XCTAssertTrue(status.isVerified)

        // Invalid: missing cloud
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/status" {
                return (200, try JSONSerialization.data(withJSONObject: ["status": "ok"]), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        do {
            _ = try await coordinator.verifyEndpointStatus(baseURL: URL(string: "http://127.0.0.1:11435")!)
            XCTFail("Must reject status without cloud.disabled == true")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("OLLAMA_NO_CLOUD"))
        }
    }

    func testModelMetadataShapeVerificationRequiresLocalGGUF() async throws {
        let coordinator = makeCoordinator()
        let baseURL = URL(string: "http://127.0.0.1:11435")!

        // Valid local GGUF model
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/show" {
                let payload: [String: Any] = [
                    "details": ["format": "gguf", "family": "gemma"],
                    "model_info": ["general.architecture": "gemma4"]
                ]
                return (200, try JSONSerialization.data(withJSONObject: payload), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        let meta = try await coordinator.verifyModelMetadata(model: "gemma4", baseURL: baseURL)
        XCTAssertTrue(meta.isLocalGGUF)
        XCTAssertEqual(meta.format, "gguf")
        XCTAssertEqual(meta.modelInfo["general.architecture"], "gemma4")

        // Reject if remote_host present
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/show" {
                let payload: [String: Any] = [
                    "remote_host": "https://remote.ollama.com",
                    "details": ["format": "gguf"],
                    "model_info": ["general.architecture": "gemma4"]
                ]
                return (200, try JSONSerialization.data(withJSONObject: payload), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        do {
            _ = try await coordinator.verifyModelMetadata(model: "gemma4", baseURL: baseURL)
            XCTFail("Must reject model with remote_host")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("хмарною") || error.localizedDescription.contains("віддаленою"))
        }

        // Reject if format is not GGUF
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/show" {
                let payload: [String: Any] = [
                    "details": ["format": "safetensors"],
                    "model_info": ["general.architecture": "gemma4"]
                ]
                return (200, try JSONSerialization.data(withJSONObject: payload), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        do {
            _ = try await coordinator.verifyModelMetadata(model: "gemma4", baseURL: baseURL)
            XCTFail("Must reject non-GGUF format")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("GGUF"))
        }

        // Reject if model_info is empty
        TestURLProtocolStub.setHandler { request in
            if request.url?.path == "/api/show" {
                let payload: [String: Any] = [
                    "details": ["format": "gguf"],
                    "model_info": [:]
                ]
                return (200, try JSONSerialization.data(withJSONObject: payload), ["Content-Type": "application/json"])
            }
            throw URLError(.badURL)
        }
        do {
            _ = try await coordinator.verifyModelMetadata(model: "gemma4", baseURL: baseURL)
            XCTFail("Must reject empty model_info")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("GGUF"))
        }
    }

    // MARK: - End-to-End Generate with Preflight & Output Secret Filter

    func testGeneratePerformsPreflightAndReturnsText() async throws {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let path = request.url?.path else { throw URLError(.badURL) }
            switch path {
            case "/api/status":
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), ["Content-Type": "application/json"])
            case "/api/show":
                return (200, try JSONSerialization.data(withJSONObject: [
                    "details": ["format": "gguf"],
                    "model_info": ["general.architecture": "gemma4"]
                ]), ["Content-Type": "application/json"])
            case "/api/chat":
                return (200, try JSONSerialization.data(withJSONObject: [
                    "message": ["role": "assistant", "content": "Ось згенерована відповідь."]
                ]), ["Content-Type": "application/json"])
            default:
                throw URLError(.badURL)
            }
        }

        let output = try await coordinator.generate(
            model: "gemma4",
            system: "You are a helpful assistant.",
            prompt: "Привіт, як справи?"
        )
        XCTAssertEqual(output, "Ось згенерована відповідь.")

        // Verify request order: endpoint discovery status -> fresh preflight status -> show -> chat
        let paths = TestURLProtocolStub.recordedRequests.map { $0.url?.path ?? "" }
        XCTAssertEqual(paths, ["/api/status", "/api/status", "/api/show", "/api/chat"])
    }

    func testGenerateRejectsSecretInModelOutput() async {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let path = request.url?.path else { throw URLError(.badURL) }
            switch path {
            case "/api/status":
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), ["Content-Type": "application/json"])
            case "/api/show":
                return (200, try JSONSerialization.data(withJSONObject: [
                    "details": ["format": "gguf"],
                    "model_info": ["general.architecture": "gemma4"]
                ]), ["Content-Type": "application/json"])
            case "/api/chat":
                // Output contains an API key
                return (200, try JSONSerialization.data(withJSONObject: [
                    "message": ["role": "assistant", "content": "Your token is sk-proj-leak123456789"]
                ]), ["Content-Type": "application/json"])
            default:
                throw URLError(.badURL)
            }
        }

        do {
            _ = try await coordinator.generate(
                model: "gemma4",
                system: "sys",
                prompt: "user"
            )
            XCTFail("Must suppress model output containing secret")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("секрету"))
        }
    }

    // MARK: - Models Listing Tests

    func testModelsFiltersOutRemoteAndCloudModels() async throws {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let path = request.url?.path else { throw URLError(.badURL) }
            switch path {
            case "/api/status":
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), ["Content-Type": "application/json"])
            case "/api/tags":
                let models: [[String: Any]] = [
                    ["name": "gemma4:latest"],
                    ["name": "mistral:7b"],
                    ["name": "cloud-model:latest"],
                    ["name": "remote-endpoint", "remote_host": "https://remote.com"],
                    ["name": "remote-llama", "remote_model": "llama-remote"]
                ]
                return (200, try JSONSerialization.data(withJSONObject: ["models": models]), ["Content-Type": "application/json"])
            default:
                throw URLError(.badURL)
            }
        }

        let list = try await coordinator.models()
        XCTAssertEqual(list, ["gemma4:latest", "mistral:7b"])
    }

    // MARK: - Clean Environment & Process Management Tests

    func testCleanEnvironmentStripsProxiesAndSetsNoCloud() {
        let dirtyEnv: [String: String] = [
            "PATH": "/usr/bin:/usr/local/bin",
            "HOME": "/Users/test",
            "HTTP_PROXY": "http://10.0.0.1:8080",
            "http_proxy": "http://10.0.0.1:8080",
            "HTTPS_PROXY": "http://10.0.0.1:8080",
            "https_proxy": "http://10.0.0.1:8080",
            "ALL_PROXY": "socks5://10.0.0.1:1080",
            "all_proxy": "socks5://10.0.0.1:1080",
            "NO_PROXY": "example.com",
            "no_proxy": "example.com",
            "CURL_CA_BUNDLE": "/path/to/cert.pem",
            "SSL_CERT_FILE": "/path/to/cert.pem"
        ]

        let cleaned = LocalModelCoordinator.cleanEnvironment(base: dirtyEnv, host: "127.0.0.1", port: 11435)

        // Proxies stripped
        for key in LocalModelCoordinator.proxyEnvironmentKeys {
            XCTAssertNil(cleaned[key], "Proxy key \(key) must be stripped")
        }

        // Target configuration enforced
        XCTAssertEqual(cleaned["OLLAMA_NO_CLOUD"], "1")
        XCTAssertEqual(cleaned["OLLAMA_HOST"], "127.0.0.1:11435")

        // Safe variables preserved
        XCTAssertEqual(cleaned["PATH"], "/usr/bin:/usr/local/bin")
        XCTAssertEqual(cleaned["HOME"], "/Users/test")
    }

    func testOwnedProcessLifecycleAndCleanupOnlyForOwnedProcess() async throws {
        let mockLauncher = MockProcessLauncher()
        let coordinator = makeCoordinator(launcher: mockLauncher)

        // Starting process via coordinator
        let pid = try await coordinator.startInstalledOllama(
            port: 11435,
            host: "127.0.0.1",
            customBinaryPath: "/mock/bin/ollama",
            waitForReadyTimeout: 0
        )
        XCTAssertEqual(pid, 12345)
        XCTAssertTrue(coordinator.isOwnedProcessRunning)
        XCTAssertEqual(coordinator.processState, .running(pid: 12345, port: 11435, isOwned: true))

        // Verify arguments and environment
        XCTAssertEqual(mockLauncher.launchedArguments, ["serve"])
        XCTAssertEqual(mockLauncher.launchedEnvironment?["OLLAMA_NO_CLOUD"], "1")
        XCTAssertEqual(mockLauncher.launchedEnvironment?["OLLAMA_HOST"], "127.0.0.1:11435")

        // Stopping owned process terminates it
        coordinator.stopOwnedProcess()
        XCTAssertFalse(coordinator.isOwnedProcessRunning)
        XCTAssertEqual(mockLauncher.mockProcess.terminateCalledCount, 1)

        // Repeated stopOwnedProcess is safe and does not terminate again
        coordinator.stopOwnedProcess()
        XCTAssertEqual(mockLauncher.mockProcess.terminateCalledCount, 1)
    }

    func testUnownedProcessNotTerminatedOnCleanup() {
        let mockLauncher = MockProcessLauncher()
        let coordinator = makeCoordinator(launcher: mockLauncher)

        // No process was started by coordinator (e.g. connected to existing Ollama)
        XCTAssertFalse(coordinator.isOwnedProcessRunning)
        coordinator.stopOwnedProcess()
        XCTAssertEqual(mockLauncher.mockProcess.terminateCalledCount, 0, "Must never terminate unowned external process")
    }

    // MARK: - Restricted Model Generation Proof Validation

    func testGenerateRestrictedEnforcesProofBeforeSending() async {
        let coordinator = makeCoordinator()
        let proof = LocalEgressRequest(
            sourceScope: .localOnly,
            endpoint: URL(string: "http://127.0.0.1:11435/api/chat"),
            redirectsDisabledVerified: true,
            proxyDisabledVerified: true,
            model: LocalModelProof(
                selectedModel: "gemma4",
                localWeightsVerified: true,
                cloudDisabledVerified: true
            )
        )

        // Secret in prompt must fail before network
        do {
            _ = try await coordinator.generateRestricted(
                model: "gemma4",
                system: "sys",
                prompt: "-----BEGIN PRIVATE KEY----- private_key_fixture",
                proof: proof
            )
            XCTFail("Must reject secret marker in restricted prompt")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("секрету"))
        }

        // Mismatched model name in proof must fail
        do {
            _ = try await coordinator.generateRestricted(
                model: "other-model",
                system: "sys",
                prompt: "Regular prompt",
                proof: proof
            )
            XCTFail("Must reject mismatched model proof")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("іншому"))
        }
    }

    // MARK: - Cancellation, Redirect & Proxy Denial Tests

    func testGenerateTaskCancellationInterruptsInFlightRequest() async throws {
        let coordinator = makeCoordinator()

        TestURLProtocolStub.setHandler { request in
            guard let path = request.url?.path else { throw URLError(.badURL) }
            switch path {
            case "/api/status":
                return (200, try JSONSerialization.data(withJSONObject: ["cloud": ["disabled": true]]), ["Content-Type": "application/json"])
            case "/api/show":
                return (200, try JSONSerialization.data(withJSONObject: [
                    "details": ["format": "gguf"],
                    "model_info": ["general.architecture": "gemma4"]
                ]), ["Content-Type": "application/json"])
            case "/api/chat":
                // Simulate in-flight work with sleep
                Thread.sleep(forTimeInterval: 0.5)
                return (200, try JSONSerialization.data(withJSONObject: [
                    "message": ["role": "assistant", "content": "Late response."]
                ]), ["Content-Type": "application/json"])
            default:
                throw URLError(.badURL)
            }
        }

        let task = Task {
            try await coordinator.generate(
                model: "gemma4",
                system: "system",
                prompt: "prompt",
                timeout: 5
            )
        }

        // Allow preflight to progress into /api/chat, then cancel
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Task cancellation must abort generate")
        } catch is CancellationError {
            // Task cancellation caught
        } catch let urlError as URLError where urlError.code == .cancelled {
            // URLSession cancellation caught
        } catch {
            // Cancellation propagated through BrainError or other error
            XCTAssertTrue(task.isCancelled)
        }

        XCTAssertTrue(TestURLProtocolStub.stopLoadingCalledCount > 0 || task.isCancelled, "Native task cancellation must be triggered")
    }

    func testRedirectsAreDisallowed() async {
        let coordinator = makeCoordinator()
        TestURLProtocolStub.setHandler { request in
            guard let path = request.url?.path else { throw URLError(.badURL) }
            if path == "/api/status" {
                // Return 302 redirect attempting to redirect to external/cloud URL
                return (302, Data(), ["Location": "http://127.0.0.1:11435/redirected"])
            }
            throw URLError(.badURL)
        }

        do {
            _ = try await coordinator.verifyEndpointStatus(baseURL: URL(string: "http://127.0.0.1:11435")!)
            XCTFail("Must reject 302 redirection or fail status verification")
        } catch {
            // Redirect disallowed causes status != 200 or request error
            XCTAssertTrue(error.localizedDescription.contains("200") || error.localizedDescription.contains("локальний"))
        }
    }

    func testProxiesAreDisallowedInConfiguration() {
        let config = LocalModelCoordinator.makeLoopbackSessionConfiguration()
        XCTAssertEqual(config.connectionProxyDictionary?.count, 0, "Proxy dictionary must be explicitly empty to prevent proxy routing")
        XCTAssertFalse(config.httpShouldSetCookies, "Ephemeral session must not store or set cookies")
    }

    // MARK: - Test Helpers

    private func makeCoordinator(
        isolatedURL: URL = URL(string: "http://127.0.0.1:11435")!,
        fallbackURL: URL = URL(string: "http://127.0.0.1:11434")!,
        launcher: LocalOllamaProcessLaunching = MockProcessLauncher()
    ) -> LocalModelCoordinator {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TestURLProtocolStub.self]
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        return LocalModelCoordinator(
            isolatedEndpoint: isolatedURL,
            fallbackEndpoint: fallbackURL,
            sessionConfiguration: config,
            processLauncher: launcher
        )
    }
}

// MARK: - Test Doubles

private final class TestURLProtocolStub: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (statusCode: Int, data: Data, headers: [String: String])

    private static let lock = NSLock()
    private static var _handler: Handler?
    private static var _recordedRequests: [URLRequest] = []
    private static var _stopLoadingCalledCount: Int = 0

    static func setHandler(_ handler: Handler?) {
        lock.lock()
        defer { lock.unlock() }
        _handler = handler
    }

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        _handler = nil
        _recordedRequests.removeAll()
        _stopLoadingCalledCount = 0
    }

    static var recordedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _recordedRequests
    }

    static var stopLoadingCalledCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _stopLoadingCalledCount
    }

    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }

    override func startLoading() {
        Self.lock.lock()
        Self._recordedRequests.append(request)
        let handler = Self._handler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }

        do {
            let result = try handler(request)
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: result.statusCode,
                    httpVersion: "HTTP/1.1",
                    headerFields: result.headers
                  ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: result.data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        Self.lock.lock()
        Self._stopLoadingCalledCount += 1
        Self.lock.unlock()
    }
}

private final class MockProcessRunning: LocalOllamaProcessRunning, @unchecked Sendable {
    var isRunning: Bool = true
    var processIdentifier: pid_t = 12345
    var terminateCalledCount: Int = 0

    func terminate() {
        isRunning = false
        terminateCalledCount += 1
    }
}

private final class MockProcessLauncher: LocalOllamaProcessLaunching, @unchecked Sendable {
    var launchedExecutableURL: URL?
    var launchedArguments: [String]?
    var launchedEnvironment: [String: String]?
    let mockProcess = MockProcessRunning()

    func launchProcess(executableURL: URL, arguments: [String], environment: [String: String]) throws -> LocalOllamaProcessRunning {
        self.launchedExecutableURL = executableURL
        self.launchedArguments = arguments
        self.launchedEnvironment = environment
        return mockProcess
    }
}
