//
//  PingFidoTests.swift
//  PingFidoTests
//
//  Copyright (c) 2025 - 2026 Ping Identity Corporation. All rights reserved.
//
//  This software may be modified and distributed under the terms
//  of the MIT license. See the LICENSE file for details.
//

import XCTest
@testable import PingFido
@testable import PingJourneyPlugin
@testable import PingJourney
@testable import PingOrchestrate
import AuthenticationServices

class PingFidoTests: XCTestCase {

    var fido: Fido!
    
    override func setUp() {
        super.setUp()
        fido = Fido()
    }
    
    override func tearDown() {
        fido = nil
        super.tearDown()
    }

    @MainActor func testRegisterAssosiatedDomainError() {
        let options: [String: Any] = [
            "rp": [
                "id": "example.com",
                "name": "Example Corp"
            ],
            "user": [
                "id": "testuser",
                "name": "testuser",
                "displayName": "Test User"
            ],
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "pubKeyCredParams": [
                ["type": "public-key", "alg": -7]
            ]
        ]
        
        let expectation = self.expectation(description: "FIDO registration expectation")
        let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        guard let scene = windowScene else {
            XCTFail("No UIWindowScene available")
            return
        }
        let window = UIWindow(windowScene: scene)
        
        fido.register(options: options, window: window) { result in
            switch result {
            case .success( _):
                XCTFail("Expected to fail, got success")
                expectation.fulfill()
            case .failure(let error):
                print("Authentication error: \(error.localizedDescription)")
                
                // Accept multiple valid failure scenarios on different devices
                let errorMessage = error.localizedDescription
                let validErrors = [
                    "not associated with domain example.com",
                    "Cannot perform passkey request because neither passcode nor biometrics are set up",
                    "NotAllowedError",
                    "InvalidStateError",
                    "NotSupportedError"
                ]
                
                let isValidError = validErrors.contains { validError in
                    errorMessage.contains(validError)
                }
                
                XCTAssertTrue(
                    isValidError,
                    "Expected one of \(validErrors), but got: \(errorMessage)"
                )
                expectation.fulfill()
            }
        }
        
        waitForExpectations(timeout: 2, handler: nil)
    }

    @MainActor func testAuthenticateAssosiatedDomainError() {
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        
        let expectation = self.expectation(description: "FIDO authentication expectation")
        let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        guard let scene = windowScene else {
            XCTFail("No UIWindowScene available")
            return
        }
        let window = UIWindow(windowScene: scene)
        
        fido.authenticate(options: options, window: window) { result in
            switch result {
            case .success( _):
                XCTFail("Expected to fail, got success")
                expectation.fulfill()
            case .failure(let error):
                print("Authentication error: \(error.localizedDescription)")
                
                // Accept multiple valid failure scenarios on different devices
                let errorMessage = error.localizedDescription
                let validErrors = [
                    "not associated with domain example.com",
                    "Cannot perform passkey request because neither passcode nor biometrics are set up",
                    "NotAllowedError",
                    "InvalidStateError",
                    "NotSupportedError"
                ]
                
                let isValidError = validErrors.contains { validError in
                    errorMessage.contains(validError)
                }
                
                XCTAssertTrue(
                    isValidError,
                    "Expected one of \(validErrors), but got: \(errorMessage)"
                )
                expectation.fulfill()
            }
        }
        
        waitForExpectations(timeout: 2, handler: nil)
    }
    
    @MainActor func testPlatformRegistrationRequestCarriesDisplayName() {
        // Arrange — build a minimal platform-only creation options dict.
        // authenticatorAttachment: "platform" forces only the platform (passkey) request path.
        let displayName = "Jane Doe"
        let userName   = "janedoe"
        let options: [String: Any] = [
            "rp": ["id": "example.com", "name": "Example Corp"],
            "user": ["id": "testuser", "name": userName, "displayName": displayName],
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "pubKeyCredParams": [["type": "public-key", "alg": -7]],
            "authenticatorSelection": ["authenticatorAttachment": "platform"]
        ]

        // Capture the request before performRequests() reaches the system.
        var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }

        let window = UIWindow()
        fido.register(options: options, window: window) { _ in }

        XCTAssertNotNil(capturedRequest, "Platform registration request was not created")
        XCTAssertEqual(capturedRequest?.displayName, displayName)
        // When displayName is present, createPlatformRequest passes it as the `name` argument
        // to createCredentialRegistrationRequest — this is the value shown in the system sheet.
        XCTAssertEqual(capturedRequest?.name, displayName)
    }

    private func registrationOptions(userID: String, attachment: String? = nil) -> [String: Any] {
        var options: [String: Any] = [
            "rp": ["id": "example.com", "name": "Example Corp"],
            "user": ["id": userID, "name": "janedoe", "displayName": "Jane Doe"],
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "pubKeyCredParams": [["type": "public-key", "alg": -7]]
        ]
        if let attachment {
            options["authenticatorSelection"] = ["authenticatorAttachment": attachment]
        }
        return options
    }

    @MainActor func testRegisterBase64UserIDProducesRawBytesOnPlatformRequest() {
        var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }

        fido.register(options: registrationOptions(userID: "+/+/", attachment: "platform"),
                      window: UIWindow(),
                      userIDEncoding: .base64) { _ in }

        XCTAssertNotNil(capturedRequest, "Platform registration request was not created")
        XCTAssertEqual(capturedRequest?.userID, Data([0xFB, 0xFF, 0xBF]))
    }

    @MainActor func testRegisterBase64AcceptsUrlSafeAndUnpaddedUserID() {
        let cases: [(input: String, expected: Data)] = [
            ("-_-_", Data([0xFB, 0xFF, 0xBF])),
            ("+/8=", Data([0xFB, 0xFF])),
            ("+/8", Data([0xFB, 0xFF])),
            ("-_8", Data([0xFB, 0xFF]))
        ]

        for testCase in cases {
            var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
            fido.testRequestCapture = { request in
                capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
            }

            fido.register(options: registrationOptions(userID: testCase.input, attachment: "platform"),
                          window: UIWindow(),
                          userIDEncoding: .base64) { _ in }

            XCTAssertEqual(capturedRequest?.userID, testCase.expected, "Unexpected user ID bytes for input \(testCase.input)")
        }
    }

    @MainActor func testRegisterBase64UserIDProducesRawBytesOnSecurityKeyRequest() {
        var capturedRequest: ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest
        }

        fido.register(options: registrationOptions(userID: "+/+/", attachment: "cross-platform"),
                      window: UIWindow(),
                      userIDEncoding: .base64) { _ in }

        XCTAssertNotNil(capturedRequest, "Security key registration request was not created")
        XCTAssertEqual(capturedRequest?.userID, Data([0xFB, 0xFF, 0xBF]))
    }

    @MainActor func testRegisterDefaultEncodingKeepsUTF8UserID() {
        var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }

        fido.register(options: registrationOptions(userID: "testuser", attachment: "platform"),
                      window: UIWindow()) { _ in }

        XCTAssertEqual(capturedRequest?.userID, Data("testuser".utf8))
    }

    @MainActor func testRegisterBase64StringUserIDIsDecodedNotUTF8() {
        var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }

        fido.register(options: registrationOptions(userID: "dGVzdHVzZXI", attachment: "platform"),
                      window: UIWindow(),
                      userIDEncoding: .base64) { _ in }

        XCTAssertEqual(capturedRequest?.userID, Data("testuser".utf8))
        XCTAssertNotEqual(capturedRequest?.userID, Data("dGVzdHVzZXI".utf8))
    }

    @MainActor func testRegisterBase64InvalidUserIDFailsWithoutStartingCeremony() {
        for invalidUserID in ["!!!", "a", ""] {
            var requestCaptured = false
            fido.testRequestCapture = { _ in requestCaptured = true }

            var completionError: Error?
            fido.register(options: registrationOptions(userID: invalidUserID),
                          window: UIWindow(),
                          userIDEncoding: .base64) { result in
                if case .failure(let error) = result {
                    completionError = error
                }
            }

            guard let fidoError = completionError as? FidoError, case .missingParameters = fidoError else {
                XCTFail("Expected FidoError.missingParameters for user ID '\(invalidUserID)', got \(String(describing: completionError))")
                continue
            }
            XCTAssertFalse(requestCaptured, "No ceremony should start for user ID '\(invalidUserID)'")
        }
    }

    @MainActor func testRegisterBase64SingleByteUserIDWorksForBothRequestTypes() {
        var platformRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            platformRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }
        fido.register(options: registrationOptions(userID: "+w==", attachment: "platform"),
                      window: UIWindow(),
                      userIDEncoding: .base64) { _ in }
        XCTAssertEqual(platformRequest?.userID, Data([0xFB]))

        var securityKeyRequest: ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            securityKeyRequest = request as? ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest
        }
        fido.register(options: registrationOptions(userID: "-w", attachment: "cross-platform"),
                      window: UIWindow(),
                      userIDEncoding: .base64) { _ in }
        XCTAssertEqual(securityKeyRequest?.userID, Data([0xFB]))
    }

    @MainActor func testRegisterUTF8NonASCIIUserIDUsesItsUTF8Bytes() {
        var capturedRequest: ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest?
        fido.testRequestCapture = { request in
            capturedRequest = request as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        }

        fido.register(options: registrationOptions(userID: "üser-é", attachment: "platform"),
                      window: UIWindow(),
                      userIDEncoding: .utf8) { _ in }

        XCTAssertEqual(capturedRequest?.userID, Data([0xC3, 0xBC, 0x73, 0x65, 0x72, 0x2D, 0xC3, 0xA9]))
    }

    @MainActor func testRegisterBase64UserIDWithWhitespaceFails() {
        for invalidUserID in ["dGVz dHVz", "dGVzdHVz\n", "dGVz\ndHVz", " dGVzdHVz"] {
            var requestCaptured = false
            fido.testRequestCapture = { _ in requestCaptured = true }

            var completionError: Error?
            fido.register(options: registrationOptions(userID: invalidUserID),
                          window: UIWindow(),
                          userIDEncoding: .base64) { result in
                if case .failure(let error) = result {
                    completionError = error
                }
            }

            guard let fidoError = completionError as? FidoError, case .missingParameters = fidoError else {
                XCTFail("Expected FidoError.missingParameters for user ID '\(invalidUserID)', got \(String(describing: completionError))")
                continue
            }
            XCTAssertFalse(requestCaptured, "No ceremony should start for user ID '\(invalidUserID)'")
        }
    }

    @MainActor func testAuthenticatePreferImmediatelyAvailableCredentialsExcludesSecurityKeyRequest() {
        // With allowCredentials present, the default (false) ceremony builds a platform request
        // plus a security-key request. Setting preferImmediatelyAvailableCredentials to true must
        // suppress the security-key request, since a hardware key can never be "immediately available".
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com",
            "allowCredentials": [
                ["type": "public-key", "id": "Y3JlZGVudGlhbElk"]
            ]
        ]

        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in
            capturedRequests.append(request)
        }

        let window = UIWindow()
        fido.authenticate(options: options, window: window, preferImmediatelyAvailableCredentials: true) { _ in }

        XCTAssertEqual(capturedRequests.count, 1, "Only the platform request should be built when preferring immediately available credentials")
        XCTAssertTrue(capturedRequests.first is ASAuthorizationPlatformPublicKeyCredentialAssertionRequest)
        XCTAssertFalse(capturedRequests.contains { $0 is ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest })
    }

    @MainActor func testAuthenticateDefaultIncludesSecurityKeyRequestWhenAllowCredentialsPresent() {
        // Existing (default) behavior: allowCredentials present builds both a platform request
        // and a security-key request. This must be unaffected by the new option's default value.
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com",
            "allowCredentials": [
                ["type": "public-key", "id": "Y3JlZGVudGlhbElk"]
            ]
        ]

        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in
            capturedRequests.append(request)
        }

        let window = UIWindow()
        fido.authenticate(options: options, window: window) { _ in }

        XCTAssertEqual(capturedRequests.count, 2, "Both platform and security-key requests should be built by default")
        XCTAssertTrue(capturedRequests.contains { $0 is ASAuthorizationPlatformPublicKeyCredentialAssertionRequest })
        XCTAssertTrue(capturedRequests.contains { $0 is ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest })
    }

    @MainActor func testAuthenticateWithAutoFillBuildsExactlyOnePlatformRequest() {
        // performAutoFillAssistedRequests() requires exactly one platform assertion request —
        // no security-key branch, unlike authenticate(), even when allowCredentials is present.
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com",
            "allowCredentials": [
                ["type": "public-key", "id": "Y3JlZGVudGlhbElk"]
            ]
        ]

        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in
            capturedRequests.append(request)
        }

        let window = UIWindow()
        fido.authenticateWithAutoFill(options: options, window: window) { _ in }

        XCTAssertEqual(capturedRequests.count, 1, "Only a single platform request should be built for autofill-assisted authentication")
        XCTAssertTrue(capturedRequests.first is ASAuthorizationPlatformPublicKeyCredentialAssertionRequest)
    }

    @MainActor func testAuthenticateWithAutoFillDoesNotScheduleTimeout() {
        // Unlike authenticate()/register(), the autofill-assisted ceremony is meant to stay
        // active for the lifetime of the field, not a fixed duration.
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com",
            "timeout": 60000
        ]

        let window = UIWindow()
        fido.authenticateWithAutoFill(options: options, window: window) { _ in }

        XCTAssertNil(fido.timeoutTask, "authenticateWithAutoFill must not schedule a timeout task")
    }

    private static let allowedCredentialIDs = ["Y3JlZGVudGlhbElk", "+/+//g=="]
    private static let allowedCredentialBytes = [Data("credentialId".utf8), Data([0xFB, 0xFF, 0xBF, 0xFE])]
    private static let invalidAllowCredentialsError = FidoError.missingParameters("allowCredentials contains an id that is not valid base64")

    private func authenticationOptions(allowCredentialIDs: [String]?, timeout: Int? = nil) -> [String: Any] {
        var options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        if let allowCredentialIDs {
            options["allowCredentials"] = allowCredentialIDs.map { ["type": "public-key", "id": $0] }
        }
        if let timeout {
            options["timeout"] = timeout
        }
        return options
    }

    private struct AuthenticateRun {
        let fido: NoUIFido
        let requests: [ASAuthorizationRequest]
        let error: Error?

        var platformRequest: ASAuthorizationPlatformPublicKeyCredentialAssertionRequest? {
            requests.compactMap { $0 as? ASAuthorizationPlatformPublicKeyCredentialAssertionRequest }.first
        }

        var securityKeyRequest: ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest? {
            requests.compactMap { $0 as? ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest }.first
        }
    }

    /// Runs `authenticate` on a fresh `NoUIFido`, so a ceremony left pending by one case is never
    /// superseded by the next.
    @MainActor private func runAuthenticate(options: [String: Any], preferImmediatelyAvailableCredentials: Bool = false) -> AuthenticateRun {
        let fido = NoUIFido()
        var requests: [ASAuthorizationRequest] = []
        var error: Error?
        fido.testRequestCapture = { requests.append($0) }

        fido.authenticate(options: options, window: UIWindow(), preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials) { result in
            if case .failure(let failure) = result {
                error = failure
            }
        }
        return AuthenticateRun(fido: fido, requests: requests, error: error)
    }

    /// Runs `authenticateWithAutoFill` on a fresh `NoUIFido`.
    @MainActor private func runAuthenticateWithAutoFill(options: [String: Any]) -> AuthenticateRun {
        let fido = NoUIFido()
        var requests: [ASAuthorizationRequest] = []
        var error: Error?
        fido.testRequestCapture = { requests.append($0) }

        fido.authenticateWithAutoFill(options: options, window: UIWindow()) { result in
            if case .failure(let failure) = result {
                error = failure
            }
        }
        return AuthenticateRun(fido: fido, requests: requests, error: error)
    }

    /// A failed start must have run `cleanup()`: no controller, window, completion or timeout left behind.
    @MainActor private func assertCeremonyCleanedUp(_ run: AuthenticateRun, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(run.fido.timeoutTask, "No timeout task may be scheduled (\(context))", file: file, line: line)
        XCTAssertNil(run.fido.authorizationController, "No authorization controller may remain (\(context))", file: file, line: line)
        XCTAssertNil(run.fido.completion, "The completion must have been cleared (\(context))", file: file, line: line)
        XCTAssertNil(run.fido.window, "The window must have been cleared (\(context))", file: file, line: line)
    }

    @MainActor func testAuthenticatePlatformRequestCarriesAllowedCredentials() {
        let run = runAuthenticate(options: authenticationOptions(allowCredentialIDs: Self.allowedCredentialIDs))

        XCTAssertNil(run.error)
        XCTAssertEqual(run.requests.count, 2, "Both platform and security-key requests should be built by default")
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), Self.allowedCredentialBytes)
        XCTAssertEqual(run.securityKeyRequest?.allowedCredentials.map(\.credentialID), Self.allowedCredentialBytes)
    }

    @MainActor func testAuthenticatePlatformRequestCarriesAllowedCredentialsWhenPreferringImmediatelyAvailableCredentials() {
        let run = runAuthenticate(options: authenticationOptions(allowCredentialIDs: Self.allowedCredentialIDs),
                                  preferImmediatelyAvailableCredentials: true)

        XCTAssertNil(run.error)
        XCTAssertEqual(run.requests.count, 1, "Only the platform request should be built when preferring immediately available credentials")
        XCTAssertNil(run.securityKeyRequest)
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), Self.allowedCredentialBytes)
    }

    @MainActor func testAuthenticatePlatformRequestIsUnrestrictedWhenAllowCredentialsAbsentOrEmpty() {
        let unrestrictedLists: [[String]?] = [nil, []]

        for allowCredentialIDs in unrestrictedLists {
            let options = authenticationOptions(allowCredentialIDs: allowCredentialIDs)
            let context = "allowCredentials \(String(describing: allowCredentialIDs))"

            let defaultRun = runAuthenticate(options: options)
            XCTAssertNil(defaultRun.error, context)
            XCTAssertEqual(defaultRun.requests.count, 1, "Only the platform request should be built without an allow-list (\(context))")
            XCTAssertNil(defaultRun.securityKeyRequest, context)
            XCTAssertEqual(defaultRun.platformRequest?.allowedCredentials.isEmpty, true, context)

            let immediateRun = runAuthenticate(options: options, preferImmediatelyAvailableCredentials: true)
            XCTAssertNil(immediateRun.error, context)
            XCTAssertEqual(immediateRun.requests.count, 1, context)
            XCTAssertEqual(immediateRun.platformRequest?.allowedCredentials.isEmpty, true, context)
        }
    }

    @MainActor func testAuthenticateAllowCredentialsAcceptBase64URLAndUnpaddedIDs() {
        let cases: [(input: String, expected: Data)] = [
            ("-_-_", Data([0xFB, 0xFF, 0xBF])),
            ("-_8", Data([0xFB, 0xFF])),
            ("+/8", Data([0xFB, 0xFF])),
            ("+/8=", Data([0xFB, 0xFF]))
        ]

        for testCase in cases {
            let run = runAuthenticate(options: authenticationOptions(allowCredentialIDs: [testCase.input]))

            XCTAssertNil(run.error, "Unexpected failure for ID \(testCase.input)")
            XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), [testCase.expected], "Unexpected platform credential bytes for ID \(testCase.input)")
            XCTAssertEqual(run.securityKeyRequest?.allowedCredentials.map(\.credentialID), [testCase.expected], "Unexpected security-key credential bytes for ID \(testCase.input)")
        }
    }

    @MainActor func testAuthenticateUndecodableAllowCredentialIDFailsWithoutStartingCeremony() {
        // Characters outside the alphabet, a lone character (invalid length), an empty ID (zero bytes)
        // and embedded or trailing whitespace are all rejected.
        let undecodableLists: [[String]] = [["!!!"], ["a"], [""], ["dGVz dHVz"], ["dGVzdHVz\n"], ["!!!", "a", ""]]

        for preferImmediatelyAvailableCredentials in [false, true] {
            for allowCredentialIDs in undecodableLists {
                // A timeout is requested so that a leaked timeout task would be visible.
                let options = authenticationOptions(allowCredentialIDs: allowCredentialIDs, timeout: 60000)
                let run = runAuthenticate(options: options, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials)
                let context = "allowCredentials \(allowCredentialIDs), preferImmediatelyAvailableCredentials \(preferImmediatelyAvailableCredentials)"

                // The fixed message also proves the offending ID is not echoed.
                XCTAssertEqual(run.error as? FidoError, Self.invalidAllowCredentialsError, context)
                XCTAssertTrue(run.requests.isEmpty, "No request may be built (\(context))")
                assertCeremonyCleanedUp(run, context)
            }
        }
    }

    @MainActor func testAuthenticateMixedValidAndUndecodableAllowCredentialIDsFails() {
        // A valid entry must not rescue the list: no request may carry a narrowed allow-list.
        let mixedLists: [[String]] = [["Y3JlZGVudGlhbElk", "!!!"], ["!!!", "Y3JlZGVudGlhbElk"]]

        for preferImmediatelyAvailableCredentials in [false, true] {
            for allowCredentialIDs in mixedLists {
                let options = authenticationOptions(allowCredentialIDs: allowCredentialIDs, timeout: 60000)
                let run = runAuthenticate(options: options, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials)
                let context = "allowCredentials \(allowCredentialIDs), preferImmediatelyAvailableCredentials \(preferImmediatelyAvailableCredentials)"

                XCTAssertEqual(run.error as? FidoError, Self.invalidAllowCredentialsError, context)
                XCTAssertTrue(run.requests.isEmpty, "No request may be built (\(context))")
                assertCeremonyCleanedUp(run, context)
            }
        }
    }

    @MainActor func testAuthenticateInvalidChallengeIsReportedBeforeAllowCredentialsValidation() {
        // "a" leaves a single base64 character, which cannot be decoded as a challenge.
        var options = authenticationOptions(allowCredentialIDs: ["!!!"])
        options["challenge"] = "a"

        let run = runAuthenticate(options: options)

        XCTAssertEqual(run.error as? FidoError, .invalidChallenge)
        XCTAssertTrue(run.requests.isEmpty)
        assertCeremonyCleanedUp(run, "invalid challenge")
    }

    @MainActor func testAuthenticateWithAutoFillPlatformRequestCarriesAllowedCredentials() {
        let run = runAuthenticateWithAutoFill(options: authenticationOptions(allowCredentialIDs: Self.allowedCredentialIDs))

        XCTAssertNil(run.error)
        XCTAssertEqual(run.requests.count, 1, "Only a single platform request should be built for autofill-assisted authentication")
        XCTAssertNil(run.securityKeyRequest)
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), Self.allowedCredentialBytes)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let controller = run.fido.authorizationController as? MockASAuthorizationController
        XCTAssertEqual(controller?.performAutoFillAssistedRequestsCalled, true, "The autofill-assisted entry point should call performAutoFillAssistedRequests, not the modal performRequests")
        #endif
    }

    @MainActor func testAuthenticateWithAutoFillPlatformRequestIsUnrestrictedWhenAllowCredentialsAbsentOrEmpty() {
        let unrestrictedLists: [[String]?] = [nil, []]

        for allowCredentialIDs in unrestrictedLists {
            let run = runAuthenticateWithAutoFill(options: authenticationOptions(allowCredentialIDs: allowCredentialIDs))
            let context = "allowCredentials \(String(describing: allowCredentialIDs))"

            XCTAssertNil(run.error, context)
            XCTAssertEqual(run.requests.count, 1, context)
            XCTAssertNil(run.securityKeyRequest, context)
            XCTAssertEqual(run.platformRequest?.allowedCredentials.isEmpty, true, context)
        }
    }

    @MainActor func testAuthenticateWithAutoFillAllowCredentialsAcceptBase64URLIDs() {
        let run = runAuthenticateWithAutoFill(options: authenticationOptions(allowCredentialIDs: ["-_-_"]))

        XCTAssertNil(run.error)
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), [Data([0xFB, 0xFF, 0xBF])])
    }

    @MainActor func testAuthenticateWithAutoFillUndecodableAllowCredentialIDFailsWithoutStartingCeremony() {
        let undecodableLists: [[String]] = [["!!!"], [""], ["Y3JlZGVudGlhbElk", "a"]]

        for allowCredentialIDs in undecodableLists {
            let run = runAuthenticateWithAutoFill(options: authenticationOptions(allowCredentialIDs: allowCredentialIDs))
            let context = "allowCredentials \(allowCredentialIDs)"

            XCTAssertEqual(run.error as? FidoError, Self.invalidAllowCredentialsError, context)
            XCTAssertTrue(run.requests.isEmpty, "No request may be built (\(context))")
            assertCeremonyCleanedUp(run, context)
        }
    }

    @MainActor func testCancelWithNoInFlightCeremonyIsNoOp() {
        fido.cancel()

        XCTAssertNil(fido.authorizationController)
        XCTAssertNil(fido.completion)
    }

    @MainActor func testCancelCompletesInFlightCeremonySynchronouslyWithFidoErrorCanceled() {
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var capturedResult: Result<[String: Any], Error>?
        let window = UIWindow()
        fido.authenticate(options: options, window: window) { result in
            capturedResult = result
        }
        XCTAssertNotNil(fido.authorizationController, "Ceremony should be in flight before cancel")

        fido.cancel()

        guard case .failure(let error) = capturedResult else {
            XCTFail("Expected cancel() to synchronously complete the in-flight ceremony with a failure")
            return
        }
        XCTAssertEqual(error as? FidoError, .canceled)
        XCTAssertNil(fido.authorizationController)
        XCTAssertNil(fido.window)
    }

    @MainActor func testCancelWithStaleGenerationDoesNotKillNewerCeremony() {
        // cancel(generation:) is the teardown path for late-fired cancellation handlers: a
        // cancel racing with a newer ceremony's start must only kill the ceremony whose
        // generation it captured, never the unrelated newer one.
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var autoFillResult: Result<[String: Any], Error>?
        let window = UIWindow()
        fido.authenticateWithAutoFill(options: options, window: window) { result in
            autoFillResult = result
        }
        let staleGeneration = fido.ceremonyGeneration

        // A newer ceremony starts on the same singleton before the stale cancel fires. This
        // synchronously supersedes the autofill listener (autoFillResult resolves with .canceled
        // via supersedeInFlightCeremony — expected, not a stale-cancel effect).
        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in capturedRequests.append(request) }
        var secondResult: Result<[String: Any], Error>?
        fido.authenticate(options: options, window: window) { result in
            secondResult = result
        }
        let newController = fido.authorizationController
        XCTAssertNotNil(newController)

        guard case .failure(let error) = autoFillResult else {
            XCTFail("Expected the superseded autofill listener to fail with .canceled")
            return
        }
        XCTAssertEqual(error as? FidoError, .canceled)

        fido.cancel(generation: staleGeneration)

        XCTAssertEqual(capturedRequests.count, 1)
        XCTAssertTrue(fido.authorizationController === newController, "The newer ceremony must still be in flight")
        XCTAssertNil(secondResult, "The newer ceremony's completion must be untouched by the stale cancel")
    }

    @MainActor func testCancelWithCurrentGenerationCancelsInFlightCeremony() {
        // The counterpart pin: when the generation still matches (no supersede happened),
        // cancel(generation:) behaves like cancel().
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var capturedResult: Result<[String: Any], Error>?
        let window = UIWindow()

        fido.authenticateWithAutoFill(options: options, window: window) { result in
            capturedResult = result
        }
        let generation = fido.ceremonyGeneration

        fido.cancel(generation: generation)

        guard case .failure(let error) = capturedResult else {
            XCTFail("Expected cancel(generation:) to end the matching ceremony with .canceled")
            return
        }
        XCTAssertEqual(error as? FidoError, .canceled)
        XCTAssertNil(fido.authorizationController)
    }

    @MainActor func testNewCeremonySupersedesInFlightAutoFillListener() {
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var autoFillResult: Result<[String: Any], Error>?
        let window = UIWindow()
        fido.authenticateWithAutoFill(options: options, window: window) { result in
            autoFillResult = result
        }
        let autoFillController = fido.authorizationController
        XCTAssertNotNil(autoFillController)

        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in capturedRequests.append(request) }

        fido.authenticate(options: options, window: window) { _ in }

        guard case .failure(let error) = autoFillResult else {
            XCTFail("Expected the superseded autofill listener to fail with .canceled")
            return
        }
        XCTAssertEqual(error as? FidoError, .canceled)
        XCTAssertEqual(capturedRequests.count, 1, "The new authenticate() ceremony's request should have been captured")
        XCTAssertFalse(fido.authorizationController === autoFillController, "A new controller should have replaced the superseded one")
    }

    @MainActor func testStaleDelegateCallbackAfterSupersessionIsIgnored() {
        let options: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var firstResult: Result<[String: Any], Error>?
        var secondResult: Result<[String: Any], Error>?
        let window = UIWindow()

        fido.authenticateWithAutoFill(options: options, window: window) { result in
            firstResult = result
        }
        let staleController = fido.authorizationController!

        fido.authenticate(options: options, window: window) { result in
            secondResult = result
        }
        // The synchronous supersede already resolved firstResult with .canceled at this point.
        XCTAssertNotNil(firstResult)

        // Simulate a late delegate callback arriving from the now-superseded controller.
        let staleError = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.canceled.rawValue, userInfo: nil)
        fido.authorizationController(controller: staleController, didCompleteWithError: staleError)

        XCTAssertNil(secondResult, "The stale callback must not touch the new ceremony's completion")
        XCTAssertNotNil(fido.authorizationController, "The new ceremony's state must remain intact")
    }

    @MainActor func testRegisterSupersedesInFlightAutoFillListener() {
        // register() also calls supersedeInFlightCeremony() at its start; this pins that a
        // ceremony other than authenticate()/authenticateWithAutoFill can be the "new" one too.
        let authOptions: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        var autoFillResult: Result<[String: Any], Error>?
        let window = UIWindow()
        fido.authenticateWithAutoFill(options: authOptions, window: window) { result in
            autoFillResult = result
        }
        XCTAssertNotNil(fido.authorizationController)

        let registrationOptions: [String: Any] = [
            "rp": ["id": "example.com", "name": "Example Corp"],
            "user": ["id": "testuser", "name": "testuser", "displayName": "Test User"],
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "pubKeyCredParams": [["type": "public-key", "alg": -7]]
        ]
        var capturedRequests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { request in capturedRequests.append(request) }

        fido.register(options: registrationOptions, window: window) { _ in }

        guard case .failure(let error) = autoFillResult else {
            XCTFail("Expected the superseded autofill listener to fail with .canceled")
            return
        }
        XCTAssertEqual(error as? FidoError, .canceled)
        XCTAssertFalse(capturedRequests.isEmpty, "register()'s own request(s) should have been captured")
    }

    @MainActor func testRegisterEarlyFailureCompletionRunsAfterCleanupSoReentrantCeremonySurvives() {
        // The three register() early-failure paths must run cleanup() before invoking the
        // completion: a completion that synchronously starts a new ceremony would otherwise
        // have its state wiped by the trailing cleanup. The challenge, user.id and
        // no-suitable-requests paths are pinned together — they share the same ordering.
        let window = UIWindow()
        let authOptions: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
        let cases: [(options: [String: Any], expectedError: FidoError, context: String)] = [
            ([
                "rp": ["id": "example.com", "name": "Example Corp"],
                "user": ["id": "testuser", "name": "testuser", "displayName": "Test User"],
                "challenge": "a",
                "pubKeyCredParams": [["type": "public-key", "alg": -7]]
            ], .invalidChallenge, "invalid challenge"),
            ([
                "rp": ["id": "example.com", "name": "Example Corp"],
                "user": ["id": "!!!", "name": "testuser", "displayName": "Test User"],
                "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
                "pubKeyCredParams": [["type": "public-key", "alg": -7]]
            ], .missingParameters("user.id is not valid base64"), "invalid user.id"),
            ([
                "rp": ["id": "example.com", "name": "Example Corp"],
                "user": ["id": "testuser", "name": "testuser", "displayName": "Test User"],
                "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
                "pubKeyCredParams": [["type": "public-key", "alg": -7]],
                "authenticatorSelection": ["authenticatorAttachment": "platform", "requireResidentKey": false]
            ], .unsupportedAction("No suitable authentication methods available"), "no suitable requests")
        ]

        for testCase in cases {
            let fido = NoUIFido()
            var registerError: Error?
            fido.register(options: testCase.options, window: window, userIDEncoding: .base64) { result in
                if case .failure(let failure) = result {
                    registerError = failure
                }
                // Start a new ceremony synchronously from within the failure completion.
                fido.authenticate(options: authOptions, window: window) { _ in }
            }

            XCTAssertEqual(registerError as? FidoError, testCase.expectedError, testCase.context)
            XCTAssertNotNil(fido.authorizationController, "The re-entrant ceremony's controller must survive (\(testCase.context))")
            XCTAssertNotNil(fido.completion, "The re-entrant ceremony's completion must survive (\(testCase.context))")
            XCTAssertNotNil(fido.window, "The re-entrant ceremony's window must survive (\(testCase.context))")
        }
    }

    @MainActor func testStaleTimeoutAfterSupersessionIsIgnored() {
        // The timeout task's `Task.isCancelled` check runs off-actor; it can pass a moment before
        // a supersede lands on the MainActor. fireTimeout(generation:) must re-check the
        // ceremony's identity once actually isolated, so a stale timeout from a since-superseded
        // ceremony can't complete (or clean up the state of) whatever ceremony is current by then.
        let optionsWithTimeout: [String: Any] = [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com",
            "timeout": 60000
        ]
        var firstResult: Result<[String: Any], Error>?
        var secondResult: Result<[String: Any], Error>?
        let window = UIWindow()

        fido.authenticate(options: optionsWithTimeout, window: window) { result in
            firstResult = result
        }
        XCTAssertNotNil(fido.timeoutTask, "A timeout task should have been scheduled")
        let staleGeneration = fido.ceremonyGeneration

        // Supersede with a fresh ceremony before the original timeout fires.
        fido.authenticate(options: optionsWithTimeout, window: window) { result in
            secondResult = result
        }
        XCTAssertNotNil(firstResult, "The first ceremony should have been synchronously superseded")

        // Simulate the original timeout task finally reaching its MainActor body late, using the
        // generation it captured before it was superseded.
        fido.fireTimeout(generation: staleGeneration)

        XCTAssertNil(secondResult, "The stale timeout must not touch the new ceremony's completion")
        XCTAssertNotNil(fido.authorizationController, "The new ceremony's state must remain intact")
    }

    // MARK: - Completion Re-entrancy

    private static var reentrantAuthenticationOptions: [String: Any] {
        [
            "challenge": "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            "rpId": "example.com"
        ]
    }

    /// Records what the two ceremonies of a re-entrancy run completed with.
    private final class ReentrantLog {
        var firstResults: [Result<[String: Any], Error>] = []
        var secondInvocations = 0
    }

    private struct ReentrantRun {
        let fido: NoUIFido
        let firstController: ASAuthorizationController
        let firstGeneration: Int
        let log: ReentrantLog
    }

    /// Starts ceremony A through `startFirst` on a fresh `NoUIFido`. The first time A's completion runs it
    /// records the result and synchronously starts ceremony B on the same instance: an `authenticate`
    /// ceremony, or an `authenticateWithAutoFill` ceremony when `autoFillSecondCeremony` is `true`.
    @MainActor private func startCeremonyThatStartsAnotherFromItsCompletion(
        autoFillSecondCeremony: Bool,
        startFirst: (NoUIFido, @escaping (Result<[String: Any], Error>) -> Void) -> Void
    ) throws -> ReentrantRun {
        let fido = NoUIFido()
        let log = ReentrantLog()
        let window = UIWindow()

        startFirst(fido) { result in
            log.firstResults.append(result)
            // A repeated invocation of this completion must not start further ceremonies.
            guard log.firstResults.count == 1 else { return }
            let secondCompletion: (Result<[String: Any], Error>) -> Void = { _ in log.secondInvocations += 1 }
            if autoFillSecondCeremony {
                fido.authenticateWithAutoFill(options: Self.reentrantAuthenticationOptions, window: window, completion: secondCompletion)
            } else {
                fido.authenticate(options: Self.reentrantAuthenticationOptions, window: window, completion: secondCompletion)
            }
        }
        return ReentrantRun(fido: fido,
                            firstController: try XCTUnwrap(fido.authorizationController),
                            firstGeneration: fido.ceremonyGeneration,
                            log: log)
    }

    /// Ceremony A must have completed exactly once, with no extra `.canceled`, and ceremony B must be in flight.
    @MainActor private func assertFirstCompletedOnceAndSecondCeremonyIntact(_ run: ReentrantRun, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(run.log.firstResults.count, 1, "The first ceremony's completion must run exactly once (\(context))", file: file, line: line)
        XCTAssertEqual(run.log.secondInvocations, 0, "The second ceremony must still be in flight (\(context))", file: file, line: line)
        XCTAssertNotNil(run.fido.authorizationController, "The second ceremony's controller must survive (\(context))", file: file, line: line)
        XCTAssertFalse(run.fido.authorizationController === run.firstController, "The second ceremony must have its own controller (\(context))", file: file, line: line)
        XCTAssertNotNil(run.fido.completion, "The second ceremony's completion must survive (\(context))", file: file, line: line)
        XCTAssertNotNil(run.fido.window, "The second ceremony's window must survive (\(context))", file: file, line: line)
    }

    @MainActor func testDelegateErrorCompletionRunsAfterCleanupSoReentrantCeremonySurvives() throws {
        let delegateError = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.failed.rawValue, userInfo: nil)

        for autoFillSecondCeremony in [false, true] {
            let context = "autofill second ceremony \(autoFillSecondCeremony)"
            let run = try startCeremonyThatStartsAnotherFromItsCompletion(autoFillSecondCeremony: autoFillSecondCeremony) { fido, completion in
                fido.authenticate(options: Self.reentrantAuthenticationOptions, window: UIWindow(), completion: completion)
            }

            run.fido.authorizationController(controller: run.firstController, didCompleteWithError: delegateError)

            assertFirstCompletedOnceAndSecondCeremonyIntact(run, context)
            guard case .failure(let error)? = run.log.firstResults.first else {
                XCTFail("Expected the first ceremony to complete with the delegate error (\(context))")
                continue
            }
            XCTAssertEqual(error as NSError, delegateError, context)
        }
    }

    @MainActor func testTimeoutCompletionRunsAfterCleanupSoReentrantCeremonySurvives() throws {
        for autoFillSecondCeremony in [false, true] {
            let context = "autofill second ceremony \(autoFillSecondCeremony)"
            let run = try startCeremonyThatStartsAnotherFromItsCompletion(autoFillSecondCeremony: autoFillSecondCeremony) { fido, completion in
                var options = Self.reentrantAuthenticationOptions
                options["timeout"] = 60000
                fido.authenticate(options: options, window: UIWindow(), completion: completion)
            }

            run.fido.fireTimeout(generation: run.firstGeneration)

            assertFirstCompletedOnceAndSecondCeremonyIntact(run, context)
            guard case .failure(let error)? = run.log.firstResults.first else {
                XCTFail("Expected the first ceremony to complete with a timeout (\(context))")
                continue
            }
            XCTAssertEqual(error as? FidoError, .timeout, context)
        }
    }

    @MainActor func testRegistrationSuccessCompletionRunsAfterCleanupSoReentrantCeremonySurvives() throws {
        for autoFillSecondCeremony in [false, true] {
            let context = "autofill second ceremony \(autoFillSecondCeremony)"
            let run = try startCeremonyThatStartsAnotherFromItsCompletion(autoFillSecondCeremony: autoFillSecondCeremony) { fido, completion in
                fido.register(options: registrationOptions(userID: "testuser", attachment: "platform"), window: UIWindow(), completion: completion)
            }

            run.fido.didComplete(with: MockASAuthorizationPlatformPublicKeyCredentialRegistration.make())

            assertFirstCompletedOnceAndSecondCeremonyIntact(run, context)
            guard case .success(let response)? = run.log.firstResults.first else {
                XCTFail("Expected the first ceremony to complete with the registration result (\(context))")
                continue
            }
            XCTAssertEqual(response[FidoConstants.FIELD_RAW_ID] as? Data, Data("credentialID".utf8), context)
        }
    }

    @MainActor func testAssertionSuccessCompletionRunsAfterCleanupSoReentrantCeremonySurvives() throws {
        for autoFillSecondCeremony in [false, true] {
            let context = "autofill second ceremony \(autoFillSecondCeremony)"
            let run = try startCeremonyThatStartsAnotherFromItsCompletion(autoFillSecondCeremony: autoFillSecondCeremony) { fido, completion in
                fido.authenticate(options: Self.reentrantAuthenticationOptions, window: UIWindow(), completion: completion)
            }

            run.fido.didComplete(with: MockASAuthorizationPlatformPublicKeyCredentialAssertion.make())

            assertFirstCompletedOnceAndSecondCeremonyIntact(run, context)
            guard case .success(let response)? = run.log.firstResults.first else {
                XCTFail("Expected the first ceremony to complete with the assertion result (\(context))")
                continue
            }
            XCTAssertEqual(response[FidoConstants.FIELD_RAW_ID] as? Data, Data("credentialID".utf8), context)
            XCTAssertEqual(response[FidoConstants.FIELD_USER_HANDLE] as? Data, Data("userID".utf8), context)
        }
    }

    // MARK: - Server Byte Arrays

    func testServerBytesAcceptsSignedAndUnsignedBoundaries() {
        let cases: [(values: [Int], expected: [UInt8])] = [
            ([-128], [0x80]),
            ([-1], [0xFF]),
            ([0], [0x00]),
            ([127], [0x7F]),
            ([128], [0x80]),
            ([255], [0xFF]),
            ([-13], [0xF3]),
            ([200], [0xC8])
        ]

        for testCase in cases {
            XCTAssertEqual(Data(serverBytes: testCase.values), Data(testCase.expected), "Unexpected bytes for \(testCase.values)")
        }
    }

    func testServerBytesMapsEveryValueInRangeToItsByte() {
        for value in -128...255 {
            let expected = UInt8(value < 0 ? value + 256 : value)
            XCTAssertEqual(Data(serverBytes: [value]), Data([expected]), "Unexpected byte for \(value)")
        }
    }

    func testServerBytesRejectsValuesOutsideByteRange() {
        for value in [-129, 256, Int.min, Int.max] {
            XCTAssertNil(Data(serverBytes: [value]), "Value \(value) must be rejected")
        }
    }

    func testServerBytesAcceptsMixedSignedAndUnsignedValues() {
        XCTAssertEqual(Data(serverBytes: [-1, 200]), Data([0xFF, 0xC8]))
    }

    func testServerBytesRejectsAnArrayWithAnyOutOfRangeValue() {
        for values in [[1, 256], [256, 1], [1, 256, 2], [-129, 5]] {
            XCTAssertNil(Data(serverBytes: values), "\(values) must be rejected as a whole")
        }
    }

    func testServerBytesEmptyArrayGivesEmptyData() {
        XCTAssertEqual(Data(serverBytes: []), Data())
    }

    func testFidoRegistrationCallbackTransform() {
        let callback = FidoRegistrationCallback()
        let input: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_RELYING_PARTY_NAME: "Example Corp",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com",
            FidoConstants.FIELD_USER_ID: "testuser",
            FidoConstants.FIELD_USER_NAME: "testuser",
            FidoConstants.FIELD_DISPLAY_NAME: "Test User",
            FidoConstants.FIELD_PUB_KEY_CRED_PARAMS_INTERNAL: [
                [FidoConstants.FIELD_TYPE: "public-key", FidoConstants.FIELD_ALG: -7]
            ]
        ]
        
        let output = callback.transform(input)
        
        XCTAssertNotNil(output)
        XCTAssertEqual(output[FidoConstants.FIELD_CHALLENGE] as? String, "someChallenge")
        // Add more assertions here
    }
    
    func testFidoAuthenticationCallbackTransform() {
        let callback = FidoAuthenticationCallback()
        let input: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com"
        ]
        
        let output = callback.transform(input)
        
        XCTAssertNotNil(output)
        XCTAssertEqual(output[FidoConstants.FIELD_CHALLENGE] as? String, "someChallenge")
        // Add more assertions here
    }
    
    func testFidoAuthenticationCallbackTransformsCredentialIDsFromSignedAndUnsignedBytes() {
        // Values 128...255 arrive from serializers that emit unsigned bytes; the previous
        // Int8 conversion trapped on them. Signed values keep decoding to the same bytes.
        let callback = FidoAuthenticationCallback()
        let input: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com",
            FidoConstants.FIELD_ALLOW_CREDENTIALS_INTERNAL: [
                ["type": "public-key", "id": [200, 255]],
                ["type": "public-key", "id": [-13, -102, 1]]
            ]
        ]

        let output = callback.transform(input)

        let allowCredentials = output[FidoConstants.FIELD_ALLOW_CREDENTIALS] as? [[String: Any]]
        XCTAssertEqual(allowCredentials?.map { $0[FidoConstants.FIELD_ID] as? String }, ["yP8=", "85oB"])
    }

    func testFidoRegistrationCallbackTransformsExcludeCredentialIDsFromSignedAndUnsignedBytes() {
        let callback = FidoRegistrationCallback()
        let input: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com",
            FidoConstants.FIELD_USER_ID: "testuser",
            FidoConstants.FIELD_USER_NAME: "testuser",
            FidoConstants.FIELD_DISPLAY_NAME: "Test User",
            FidoConstants.FIELD_PUB_KEY_CRED_PARAMS_INTERNAL: [
                ["type": "public-key", "alg": -7]
            ],
            FidoConstants.FIELD_EXCLUDE_CREDENTIALS_INTERNAL: [
                ["type": "public-key", "id": [200, 255]],
                ["type": "public-key", "id": [-13, -102, 1]]
            ]
        ]

        let output = callback.transform(input)

        let excludeCredentials = output[FidoConstants.FIELD_EXCLUDE_CREDENTIALS] as? [[String: Any]]
        XCTAssertEqual(excludeCredentials?.map { $0[FidoConstants.FIELD_ID] as? String }, ["yP8=", "85oB"])
    }

    func testHandleError() {
        let callback = FidoCallback()
        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode
        
        let error = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.canceled.rawValue, userInfo: nil)
        callback.handleError(error: error)
        
        XCTAssertEqual(hiddenValueCallback.value, "ERROR::NotAllowedError:The operation was canceled.")
    }

    func testHandleErrorMapsFidoErrorCanceledToNotAllowedError() {
        // Mirrors AbstractFidoCollector's handling of the same enum case (DaVinci side) — a
        // superseded/explicitly-cancelled ceremony must map to the same NotAllowedError outcome
        // as a native ASAuthorizationError.canceled, not fall through to a generic UnknownError.
        let callback = FidoCallback()
        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode

        callback.handleError(error: FidoError.canceled)

        XCTAssertEqual(hiddenValueCallback.value, "ERROR::NotAllowedError:The operation was canceled.")
    }

    func testFidoRegistrationCallbackInit() {
        let callback = FidoRegistrationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_SUPPORTS_JSON_RESPONSE: true,
            FidoConstants.FIELD_CHALLENGE: "someChallenge"
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertTrue(callback.publicKeyCredentialCreationOptions.keys.contains(FidoConstants.FIELD_CHALLENGE))
    }
    
    func testFidoAuthenticationCallbackInit() {
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_SUPPORTS_JSON_RESPONSE: true,
            FidoConstants.FIELD_CHALLENGE: "someChallenge"
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertTrue(callback.publicKeyCredentialRequestOptions.keys.contains(FidoConstants.FIELD_CHALLENGE))
    }
}
