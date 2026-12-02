//
//  JourneyDeviceApprovalGuardTests.swift
//  JourneyTests
//
//  Copyright (c) 2026 Ping Identity Corporation. All rights reserved.
//
//  This software may be modified and distributed under the terms
//  of the MIT license. See the LICENSE file for details.
//

import XCTest
import PingJourneyPlugin
@testable import PingJourney
@testable import PingOrchestrate
@testable import PingNetwork

/// Integration tests for the RFC 8628 approving-device guard: a `verificationUriComplete`
/// passed through the public `Journey.start(_:configure:)` is validated at `start`, before
/// any authenticate request is made, and re-checked by `OidcModule`'s success handler
/// before the approval POST carries the SSO token off the device. Unlike
/// `OidcDeviceApprovalTests` (which drives the success handlers directly), these tests call
/// the public `start` entry points: where a request is made they cover the real pipeline
/// (start handlers, transport, transform, success handlers), and where validation fails
/// at `start` they prove that no request is made.
final class JourneyDeviceApprovalGuardTests: XCTestCase, @unchecked Sendable {

    override func setUp() {
        super.setUp()
        MockURLProtocol.startInterceptingRequests()
    }

    override func tearDown() {
        super.tearDown()
        MockURLProtocol.stopInterceptingRequests()
    }

    // MARK: - Helpers

    /// Matches `JourneyBackchannelTests`' values (`serverUrl` includes the `/am` deployment
    /// path segment; `realm` is `alpha`, no leading slash).
    private let serverUrl = "https://openam-sdks.forgeblocks.com/am"
    private let configRealm = "alpha"

    /// The authenticate endpoint path built by `Request.populateRequest` from `JourneyConfig.serverUrl` +
    /// `JourneyConfig.realm`: `{serverUrl}/json/realms/{realm}/authenticate`.
    private var authenticatePath: String { "/am/json/realms/\(configRealm)/authenticate" }

    /// Builds a `Journey` configured with a `JourneyConfig` whose `httpClient` is wired to
    /// `MockURLProtocol` (mirrors `JourneyBackchannelTests.makeJourney()`). `OidcModule` is
    /// attached by `createJourney` with defaults, so its initialize skips OIDC discovery and
    /// the only network calls are the ones the flow itself makes.
    private func makeJourney() -> Journey {
        Journey.createJourney { journeyConfig in
            journeyConfig.serverUrl = self.serverUrl
            journeyConfig.realm = self.configRealm
            journeyConfig.cookie = "iPlanetDirectoryPro"
            journeyConfig.httpClient = MockURLProtocol.makeClient()
        }
    }

    private func jsonResponse(statusCode: Int, url: URL, body: [String: Any]) throws -> (HTTPURLResponse, Data) {
        let data = try JSONSerialization.data(withJSONObject: body)
        return (HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: MockResponse.headers)!, data)
    }

    /// Mocks every request with a `tokenId` success response, so `start` goes straight to a
    /// `SuccessNode` whose success handlers include `OidcModule`'s device-approval logic.
    private func mockAuthenticateSuccess() {
        MockURLProtocol.requestHandler = { request in
            try self.jsonResponse(statusCode: 200, url: request.url!, body: [
                "tokenId": "test-token-id",
                "successUrl": "/am/console"
            ])
        }
    }

    /// The URL AM forwards for a backchannel flow; its host matches `serverUrl`.
    private func makeBackchannelUri() -> URL {
        URL(string: "https://openam-sdks.forgeblocks.com/am/UI/Login?realm=%2F\(configRealm)&authIndexType=\(JourneyConstants.transaction)&authIndexValue=\(UUID().uuidString)")!
    }

    /// A suspended-journey URI as passed to `resume`; only the `suspendedId` query item is used.
    private func makeResumeUri() -> URL {
        URL(string: "https://openam-sdks.forgeblocks.com/am?suspendedId=suspended-123")!
    }

    /// Counts the approval POSTs that reach `verificationUri` and answers the authenticate
    /// calls: the first with a callback node (a flow the user leaves unfinished), every later
    /// one with success.
    private final class ApprovalProbe: @unchecked Sendable {
        private let verificationUri: String
        private var authenticateCalls = 0
        private(set) var approvalCount = 0

        init(verificationUri: String) {
            self.verificationUri = verificationUri
        }

        func body(for request: URLRequest) -> [String: Any] {
            let success: [String: Any] = ["tokenId": "test-token-id", "successUrl": "/am/console"]
            if request.url?.absoluteString == verificationUri {
                approvalCount += 1
                return success
            }
            authenticateCalls += 1
            return authenticateCalls == 1 ? ["authId": "test-auth-id", "callbacks": []] : success
        }
    }

    private func mockUnfinishedThenSuccess(verificationUri: String) -> ApprovalProbe {
        let probe = ApprovalProbe(verificationUri: verificationUri)
        MockURLProtocol.requestHandler = { request in
            try self.jsonResponse(statusCode: 200, url: request.url!, body: probe.body(for: request))
        }
        return probe
    }

    // MARK: - Approval guard through the public start path

    func testStartApprovalRejectedWhenHostDoesNotMatchServerUrl() async throws {
        let journey = makeJourney()
        let verificationUri = URL(string: "https://attacker.example.com/activate?user_code=ABCD-1234")!

        // Not reached while the start-time check works. It keeps a regression a clean
        // assertion failure instead of an unhandled mock request.
        mockAuthenticateSuccess()

        let node = await journey.start("Login") { options in
            options.verificationUriComplete = verificationUri
        }

        guard let failureNode = node as? FailureNode else {
            XCTFail("Expected FailureNode but got \(type(of: node))")
            return
        }

        guard let apiError = failureNode.cause as? ApiError,
              case .error(let status, let json, let message) = apiError else {
            XCTFail("Expected ApiError cause but got \(failureNode.cause)")
            return
        }

        XCTAssertEqual(status, 400)
        XCTAssertTrue(json.isEmpty, "Expected empty json payload")
        XCTAssertEqual(message, "verificationUriComplete host does not match JourneyConfig.serverUrl")

        // Fails fast: the URL is validated at start, so no request leaves the device —
        // neither the authenticate call nor the approval POST reaches any host.
        XCTAssertTrue(MockURLProtocol.requestHistory.isEmpty,
                      "Expected no network traffic for a rejected verificationUriComplete, got \(MockURLProtocol.requestHistory.map { $0.url?.absoluteString ?? "" })")
        // The rejected URL is validated before it is stored.
        XCTAssertNil(journey.sharedContext.get(key: SharedContext.Keys.journeyVerificationUriCompleteKey),
                     "A rejected verificationUriComplete must not be stored")
    }

    /// A rejected `start` is a no-op: it must not store the rejected URL, replace or clear an
    /// approval URL stored by an earlier `start`, or overwrite the flags that a flow still in
    /// progress reads when it continues.
    func testRejectedStartLeavesExistingStateUntouched() async throws {
        let journey = makeJourney()
        let storedUri = "https://openam-sdks.forgeblocks.com/activate?user_code=WXYZ-9999"

        // Not reached while the start-time check works (see the first test).
        mockAuthenticateSuccess()
        journey.sharedContext.set(key: SharedContext.Keys.journeyVerificationUriCompleteKey, value: storedUri)
        journey.sharedContext.set(key: JourneyConstants.forceAuth, value: false)
        journey.sharedContext.set(key: JourneyConstants.noSession, value: false)

        let node = await journey.start("Login") { options in
            options.forceAuth = true
            options.noSession = true
            options.verificationUriComplete = URL(string: "https://attacker.example.com/activate?user_code=ABCD-1234")
        }

        XCTAssertTrue(node is FailureNode, "Expected FailureNode but got \(type(of: node))")
        XCTAssertEqual(journey.sharedContext.get(key: SharedContext.Keys.journeyVerificationUriCompleteKey) as? String, storedUri,
                       "A rejected start must keep the approval URL stored by an earlier start")
        XCTAssertEqual(journey.sharedContext.get(key: JourneyConstants.forceAuth) as? Bool, false,
                       "A rejected start must not overwrite forceAuth")
        XCTAssertEqual(journey.sharedContext.get(key: JourneyConstants.noSession) as? Bool, false,
                       "A rejected start must not overwrite noSession")
        XCTAssertTrue(MockURLProtocol.requestHistory.isEmpty, "A rejected start must make no request")
    }

    /// The success handler still re-checks when the shared-context key is set directly
    /// outside `start(_:configure:)` (it is public). `start(_:configure:)` stores or clears the
    /// key from its options and `start(backchannelUri:)` clears it, so the direct-set path
    /// reaches the sink through `resume(_:configure:)`, which leaves the key untouched and does
    /// not run the start-time validation: the authenticate call goes through the pipeline, the
    /// sink rejects the URL, and the approval POST never reaches the attacker host.
    func testDirectlySetKeyIsStillRejectedAtSink() async throws {
        let journey = makeJourney()
        let verificationUri = "https://attacker.example.com/activate?user_code=ABCD-1234"

        mockAuthenticateSuccess()
        journey.sharedContext.set(key: SharedContext.Keys.journeyVerificationUriCompleteKey, value: verificationUri)

        let node = await journey.resume(makeResumeUri())

        guard let failureNode = node as? FailureNode else {
            XCTFail("Expected FailureNode but got \(type(of: node))")
            return
        }
        guard let apiError = failureNode.cause as? ApiError,
              case .error(let status, _, let message) = apiError else {
            XCTFail("Expected ApiError cause but got \(failureNode.cause)")
            return
        }
        XCTAssertEqual(status, 400)
        XCTAssertEqual(message, "verificationUriComplete host does not match JourneyConfig.serverUrl")
        // The authenticate call went through the normal pipeline (the resume entry point
        // does not run the start-time validation)…
        XCTAssertTrue(MockURLProtocol.requestHistory.contains { $0.url?.path == authenticatePath },
                      "Expected an authenticate request to have been captured")
        // …but the approval POST never reached the attacker host.
        XCTAssertFalse(MockURLProtocol.requestHistory.contains { $0.url?.host?.lowercased() == "attacker.example.com" },
                       "No request should reach the attacker host")
    }

    /// Positive control: the same flow with a same-host https URL completes and the approval
    /// POST is made — proving the rejection above comes from the approval guard, not the
    /// start pipeline itself.
    func testStartApprovalAcceptedWhenHostMatchesServerUrl() async throws {
        let journey = makeJourney()
        let verificationUri = "https://openam-sdks.forgeblocks.com/activate?user_code=ABCD-1234"

        var approvalCount = 0
        MockURLProtocol.requestHandler = { request in
            if request.url?.absoluteString == verificationUri {
                approvalCount += 1
            }
            return try self.jsonResponse(statusCode: 200, url: request.url!, body: [
                "tokenId": "test-token-id",
                "successUrl": "/am/console"
            ])
        }

        let node = await journey.start("Login") { options in
            options.verificationUriComplete = URL(string: verificationUri)
        }

        XCTAssertTrue(node is SuccessNode, "Expected SuccessNode but got \(type(of: node))")
        XCTAssertTrue(MockURLProtocol.requestHistory.contains { $0.url?.path == authenticatePath },
                      "Expected an authenticate request to have been captured")
        XCTAssertEqual(approvalCount, 1, "Expected exactly one approval POST to the verification URL")
    }

    // MARK: - Consume-once through the public API

    func testStartBackchannelAfterApprovalDoesNotRepostApprovalUrl() async throws {
        let journey = makeJourney()
        let verificationUri = "https://openam-sdks.forgeblocks.com/activate?user_code=ABCD-1234"

        var approvalCount = 0
        MockURLProtocol.requestHandler = { request in
            if request.url?.absoluteString == verificationUri {
                approvalCount += 1
            }
            return try self.jsonResponse(statusCode: 200, url: request.url!, body: [
                "tokenId": "test-token-id",
                "successUrl": "/am/console"
            ])
        }

        let approvalNode = await journey.start("Login") { options in
            options.verificationUriComplete = URL(string: verificationUri)
        }
        XCTAssertTrue(approvalNode is SuccessNode, "Expected SuccessNode but got \(type(of: approvalNode))")
        XCTAssertEqual(approvalCount, 1, "First success should POST the approval once")

        // A backchannel start on the same Journey instance reaches success again, but the
        // verification URI was consumed by the first approval and must not be re-POSTed.
        let backchannelNode = await journey.start(backchannelUri: makeBackchannelUri())

        XCTAssertTrue(backchannelNode is SuccessNode, "Expected SuccessNode but got \(type(of: backchannelNode))")
        XCTAssertEqual(approvalCount, 1, "The consumed verification URI must not be re-POSTed by a later start")
    }

    // MARK: - Pending approval URL across entry points

    /// An approval URL left by a `start` that never reached success must not be posted by a
    /// later backchannel flow on the same instance.
    func testStartBackchannelDiscardsApprovalUrlLeftByUnfinishedStart() async throws {
        let journey = makeJourney()
        let verificationUri = "https://openam-sdks.forgeblocks.com/activate?user_code=ABCD-1234"
        let probe = mockUnfinishedThenSuccess(verificationUri: verificationUri)

        let unfinished = await journey.start("Login") { options in
            options.verificationUriComplete = URL(string: verificationUri)
        }
        XCTAssertTrue(unfinished is JourneyContinueNode, "Expected JourneyContinueNode but got \(type(of: unfinished))")
        XCTAssertEqual(journey.sharedContext.get(key: SharedContext.Keys.journeyVerificationUriCompleteKey) as? String, verificationUri,
                       "The approval URL stays stored until a flow reaches success")

        let backchannelNode = await journey.start(backchannelUri: makeBackchannelUri())

        XCTAssertTrue(backchannelNode is SuccessNode, "Expected SuccessNode but got \(type(of: backchannelNode))")
        XCTAssertEqual(probe.approvalCount, 0, "A backchannel flow must not approve the device from the unfinished start")
        XCTAssertNil(journey.sharedContext.get(key: SharedContext.Keys.journeyVerificationUriCompleteKey),
                     "Starting a backchannel flow must discard the pending approval URL")
    }

    /// `resume` keeps the pending approval URL: a suspended approval flow that is resumed still
    /// completes the approval, once.
    func testResumeAfterUnfinishedStartStillPostsApprovalOnce() async throws {
        let journey = makeJourney()
        let verificationUri = "https://openam-sdks.forgeblocks.com/activate?user_code=ABCD-1234"
        let probe = mockUnfinishedThenSuccess(verificationUri: verificationUri)

        let unfinished = await journey.start("Login") { options in
            options.verificationUriComplete = URL(string: verificationUri)
        }
        XCTAssertTrue(unfinished is JourneyContinueNode, "Expected JourneyContinueNode but got \(type(of: unfinished))")

        let resumed = await journey.resume(makeResumeUri())

        XCTAssertTrue(resumed is SuccessNode, "Expected SuccessNode but got \(type(of: resumed))")
        XCTAssertEqual(probe.approvalCount, 1, "A resumed approval flow must still post the approval, once")
        XCTAssertNil(journey.sharedContext.get(key: SharedContext.Keys.journeyVerificationUriCompleteKey),
                     "The approval consumes the stored URL")
    }
}
