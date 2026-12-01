
//
//  FidoCallbackTests.swift
//  PingFidoTests
//
//  Copyright (c) 2025 - 2026 Ping Identity Corporation. All rights reserved.
//
//  This software may be modified and distributed under the terms
//  of the MIT license. See the LICENSE file for details.
//

import XCTest
import AuthenticationServices
@testable import PingFido
@testable import PingJourneyPlugin
@testable import PingJourney

class FidoCallbackTests: XCTestCase {
    
    var mockFido: MockFido!
    
    override func setUp() {
        super.setUp()
        mockFido = MockFido()
    }
    
    override func tearDown() {
        mockFido = nil
        super.tearDown()
    }
    
    
    @MainActor // Mark test as running on MainActor
    func testFidoRegistrationCallbackRegister() async { // Removed 'throws'
        let callback = FidoRegistrationCallback()
        callback.fido = mockFido // Inject mock
        
        // Setup necessary Journey context for the callback
        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode
        
        // --- Test success ---
        let successResponse: [String: Any] = [
            FidoConstants.FIELD_RAW_ID: "rawId".data(using: .utf8)!,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_ATTESTATION_OBJECT: "attestationObject".data(using: .utf8)!
        ]
        mockFido.registrationResult = .success(successResponse)
        
        // Call the async version and check the Result
        let result = await callback.register(window: MockASPresentationAnchor())
        
        switch result {
        case .success(let responseDict):
            // Optional: Assert specific things about the response if needed
            XCTAssertEqual(responseDict[FidoConstants.FIELD_RAW_ID] as? Data, "rawId".data(using: .utf8)!)
            // Verify the side effect on hiddenValueCallback
            XCTAssertFalse((hiddenValueCallback.value).starts(with: "ERROR::"))
            XCTAssertTrue((hiddenValueCallback.value).contains("clientDataJSON"))
        case .failure(let error):
            XCTFail("Expected register to succeed, but it failed with \(error).")
        }
        
        // --- Test failure ---
        mockFido.registrationResult = .failure(FidoError.invalidChallenge)
        
        // Call the async version and check the Result for failure
        let failureResult = await callback.register(window: MockASPresentationAnchor())
        
        switch failureResult {
        case .success:
            XCTFail("Expected register to fail with FidoError.invalidChallenge, but it succeeded.")
        case .failure(let error):
            guard let fidoError = error as? FidoError else {
                XCTFail("Expected FidoError.invalidChallenge, but got \(error).")
                return
            }
            XCTAssertEqual(fidoError, .invalidChallenge)
            // Verify the side effect on hiddenValueCallback
            XCTAssertTrue((hiddenValueCallback.value).starts(with: "ERROR::"))
        }
    }
    
    @MainActor
    func testFidoRegistrationCallbackKeepsUTF8UserIDEncoding() async {
        let callback = FidoRegistrationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        callback.journey = journey
        callback.continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))

        mockFido.registrationResult = .success([
            FidoConstants.FIELD_RAW_ID: "rawId".data(using: .utf8)!,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_ATTESTATION_OBJECT: "attestationObject".data(using: .utf8)!
        ])

        _ = await callback.register(window: MockASPresentationAnchor())

        XCTAssertEqual(mockFido.capturedUserIDEncoding, .utf8)
    }

    @MainActor // Mark test as running on MainActor
    func testFidoAuthenticationCallbackAuthenticate() async { // Removed 'throws'
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido // Inject mock
        
        // Setup necessary Journey context
        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode
        
        // --- Test success ---
        let successResponse: [String: Any] = [
            FidoConstants.FIELD_RAW_ID: "rawId".data(using: .utf8)!,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_AUTHENTICATOR_DATA: "authenticatorData".data(using: .utf8)!,
            FidoConstants.FIELD_SIGNATURE: "signature".data(using: .utf8)!,
            FidoConstants.FIELD_USER_HANDLE: "userHandle".data(using: .utf8)!
        ]
        mockFido.authenticationResult = .success(successResponse)
        
        // Call the async version and check the Result
        let result = await callback.authenticate(window: MockASPresentationAnchor())
        
        switch result {
        case .success(let responseDict):
            // Optional: Assert specific things about the response if needed
            XCTAssertEqual(responseDict[FidoConstants.FIELD_RAW_ID] as? Data, "rawId".data(using: .utf8)!)
            // Verify the side effect on hiddenValueCallback
            XCTAssertFalse((hiddenValueCallback.value).starts(with: "ERROR::"))
            XCTAssertTrue((hiddenValueCallback.value).contains("clientDataJSON"))
        case .failure(let error):
            XCTFail("Expected authenticate to succeed, but it failed with \(error).")
        }
        
        // --- Test failure ---
        mockFido.authenticationResult = .failure(FidoError.invalidChallenge)
        
        // Call the async version and check the Result for failure
        let failureResult = await callback.authenticate(window: MockASPresentationAnchor())
        
        switch failureResult {
        case .success:
            XCTFail("Expected authenticate to fail with FidoError.invalidChallenge, but it succeeded.")
        case .failure(let error):
            guard let fidoError = error as? FidoError else {
                XCTFail("Expected FidoError.invalidChallenge, but got \(error).")
                return
            }
            XCTAssertEqual(fidoError, .invalidChallenge)
            // Verify the side effect on hiddenValueCallback
            XCTAssertTrue((hiddenValueCallback.value).starts(with: "ERROR::"))
        }
    }

    func testFidoAuthenticationCallbackParsesConditionalMediation() {
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_MEDIATION: "conditional"
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertTrue(callback.isConditionalMediationRequested)
    }

    func testFidoAuthenticationCallbackParsesLegacyConditionalFlag() {
        // Mirrors the JS SDK's defensive `mediation === 'conditional' || conditional === true`
        // check — the real AM payload can carry the redundant boolean without `mediation` set.
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_CONDITIONAL: true
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertTrue(callback.isConditionalMediationRequested)
    }

    func testFidoAuthenticationCallbackDefaultsToNonConditional() {
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge"
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertFalse(callback.isConditionalMediationRequested)
        XCTAssertTrue(callback.isManualButtonEnabled, "Defaults to true when absent from the payload")
    }

    func testFidoAuthenticationCallbackParsesManualButtonEnabled() {
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_MANUAL_BUTTON_ENABLED: false
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)
        XCTAssertFalse(callback.isManualButtonEnabled)
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillSuccess() async {
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode

        let successResponse: [String: Any] = [
            FidoConstants.FIELD_RAW_ID: "rawId".data(using: .utf8)!,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_AUTHENTICATOR_DATA: "authenticatorData".data(using: .utf8)!,
            FidoConstants.FIELD_SIGNATURE: "signature".data(using: .utf8)!,
            FidoConstants.FIELD_USER_HANDLE: "userHandle".data(using: .utf8)!
        ]
        mockFido.autoFillAuthenticationResult = .success(successResponse)

        let result = await callback.authenticateWithAutoFill(window: MockASPresentationAnchor())

        switch result {
        case .success(let responseDict):
            XCTAssertEqual(responseDict[FidoConstants.FIELD_RAW_ID] as? Data, "rawId".data(using: .utf8)!)
            XCTAssertFalse((hiddenValueCallback.value).starts(with: "ERROR::"))
        case .failure(let error):
            XCTFail("Expected authenticateWithAutoFill to succeed, but it failed with \(error).")
        }
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillSkipsHandleErrorOnFidoErrorCanceled() async {
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode
        let baseline = hiddenValueCallback.value

        mockFido.autoFillAuthenticationResult = .failure(FidoError.canceled)

        let result = await callback.authenticateWithAutoFill(window: MockASPresentationAnchor())

        switch result {
        case .success:
            XCTFail("Expected authenticateWithAutoFill to fail with FidoError.canceled")
        case .failure(let error):
            guard let fidoError = error as? FidoError else {
                XCTFail("Expected FidoError.canceled, but got \(error).")
                return
            }
            XCTAssertEqual(fidoError, .canceled)
            XCTAssertEqual(hiddenValueCallback.value, baseline, "A superseded/cancelled Conditional UI ceremony must not write to WEB_AUTHN_OUTCOME")
        }
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillSkipsHandleErrorOnNativeCanceled() async {
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode
        let baseline = hiddenValueCallback.value

        let nativeCanceled = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.canceled.rawValue, userInfo: nil)
        mockFido.autoFillAuthenticationResult = .failure(nativeCanceled)

        let result = await callback.authenticateWithAutoFill(window: MockASPresentationAnchor())

        switch result {
        case .success:
            XCTFail("Expected authenticateWithAutoFill to fail with the native cancellation error")
        case .failure:
            XCTAssertEqual(hiddenValueCallback.value, baseline, "A native cancellation on the mediated path must not write to WEB_AUTHN_OUTCOME")
        }
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillStillHandlesNonCancellationErrors() async {
        // The mediated path's silent-cancellation behavior must not blanket-suppress genuine
        // errors: a non-cancellation failure (e.g. invalidChallenge) still has to go through
        // handleError and report to the server.
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode

        mockFido.autoFillAuthenticationResult = .failure(FidoError.invalidChallenge)

        let result = await callback.authenticateWithAutoFill(window: MockASPresentationAnchor())

        switch result {
        case .success:
            XCTFail("Expected authenticateWithAutoFill to fail with FidoError.invalidChallenge")
        case .failure(let error):
            XCTAssertEqual(error as? FidoError, .invalidChallenge)
        }
        // handleError's pre-existing mapping for invalidChallenge on the Journey side: not a
        // cancellation, so it must be reported (the specific DOMException code here is
        // unchanged legacy behavior — UnknownError via the generic fallback).
        XCTAssertEqual(hiddenValueCallback.value, "ERROR::UnknownError:Invalid challenge")
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateStillReportsNativeCanceledAsNotAllowedError() async {
        // Regression pin: the traditional (button-triggered) path's handling of a native
        // ASAuthorizationError.canceled must be completely unchanged by the mediated path's
        // new silent-cancellation behavior.
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let journey = Journey.createJourney()
        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        let continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))
        callback.journey = journey
        callback.continueNode = continueNode

        let nativeCanceled = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.canceled.rawValue, userInfo: nil)
        mockFido.authenticationResult = .failure(nativeCanceled)

        _ = await callback.authenticate(window: MockASPresentationAnchor())

        XCTAssertEqual(hiddenValueCallback.value, "ERROR::NotAllowedError:The operation was canceled.")
    }

    @MainActor
    func testFidoCallbackCancelDelegatesToFido() {
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        callback.cancel()

        XCTAssertTrue(mockFido.cancelCalled)
    }

    @MainActor
    func testFidoAuthenticationCallbackKeepsUTF8UserHandle() async {
        let callback = FidoAuthenticationCallback()
        callback.fido = mockFido

        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        callback.journey = Journey.createJourney()
        callback.continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))

        let credentialID = Data([0xFB, 0xFF, 0xBF, 0xFE])
        mockFido.authenticationResult = .success([
            FidoConstants.FIELD_RAW_ID: credentialID,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_AUTHENTICATOR_DATA: "authenticatorData".data(using: .utf8)!,
            FidoConstants.FIELD_SIGNATURE: "signature".data(using: .utf8)!,
            FidoConstants.FIELD_USER_HANDLE: Data("userHandle".utf8)
        ])

        _ = await callback.authenticate(window: MockASPresentationAnchor())

        let components = hiddenValueCallback.value.components(separatedBy: FidoConstants.DATA_SEPARATOR)
        XCTAssertEqual(components.last, "userHandle")
        XCTAssertEqual(components.count >= 2 ? components[components.count - 2] : nil, "-_-__g")
    }

    @MainActor
    func testFidoAuthenticationCallbackForwardsPreferImmediatelyAvailableCredentials() async {
        let successResponse: [String: Any] = [
            FidoConstants.FIELD_RAW_ID: "rawId".data(using: .utf8)!,
            FidoConstants.FIELD_CLIENT_DATA_JSON: "clientDataJSON".data(using: .utf8)!,
            FidoConstants.FIELD_AUTHENTICATOR_DATA: "authenticatorData".data(using: .utf8)!,
            FidoConstants.FIELD_SIGNATURE: "signature".data(using: .utf8)!,
            FidoConstants.FIELD_USER_HANDLE: "userHandle".data(using: .utf8)!
        ]

        // Defaults to false, preserving the existing full sign-in behavior (backwards compatible).
        let defaultMock = MockFido()
        defaultMock.authenticationResult = .success(successResponse)
        let defaultCallback = FidoAuthenticationCallback()
        defaultCallback.fido = defaultMock
        _ = await defaultCallback.authenticate(window: MockASPresentationAnchor())
        XCTAssertEqual(defaultMock.capturedPreferImmediatelyAvailableCredentials, false)

        // Explicitly requesting local-only credentials is forwarded to the underlying Fido manager.
        let preferMock = MockFido()
        preferMock.authenticationResult = .success(successResponse)
        let preferCallback = FidoAuthenticationCallback()
        preferCallback.fido = preferMock
        _ = await preferCallback.authenticate(window: MockASPresentationAnchor(), preferImmediatelyAvailableCredentials: true)
        XCTAssertEqual(preferMock.capturedPreferImmediatelyAvailableCredentials, true)
    }

    // MARK: - Allow-List Tests

    // Signed values -5, -1, -65, -2 are the bytes FB FF BF FE, and -13, -102, 1 are F3 9A 01.
    private static let signedAllowCredentialIDs = [[-5, -1, -65, -2], [-13, -102, 1]]
    private static let allowCredentialBytes = [Data([0xFB, 0xFF, 0xBF, 0xFE]), Data([0xF3, 0x9A, 0x01])]
    private static let invalidAllowCredentialsError = FidoError.missingParameters("allowCredentials contains an id that is not valid base64")

    private struct AllowCredentialsRun {
        let requests: [ASAuthorizationRequest]
        let result: Result<[String: Any], Error>
        let hiddenValueCallback: HiddenValueCallback

        var platformRequest: ASAuthorizationPlatformPublicKeyCredentialAssertionRequest? {
            requests.compactMap { $0 as? ASAuthorizationPlatformPublicKeyCredentialAssertionRequest }.first
        }

        var securityKeyRequest: ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest? {
            requests.compactMap { $0 as? ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest }.first
        }
    }

    /// Runs the callback's `authenticate(window:)`, or `authenticateWithAutoFill(window:)` when `autoFill`
    /// is `true`, against a real `Fido` without system UI and returns the captured requests.
    /// The pending ceremony is completed from the capture hook so that the call returns.
    @MainActor
    private func runCallbackWithRealFido(allowCredentialIDs: [[Int]], autoFill: Bool) async -> AllowCredentialsRun {
        let callback = FidoAuthenticationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com",
            FidoConstants.FIELD_ALLOW_CREDENTIALS_INTERNAL: allowCredentialIDs.map { id -> [String: Any] in
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: id]
            }
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)

        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        callback.journey = Journey.createJourney()
        callback.continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))

        let fido = NoUIFido()
        callback.fido = fido
        var requests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { [unowned fido] request in
            requests.append(request)
            let completion = fido.completion
            fido.completion = nil
            completion?(.failure(FidoError.canceled))
        }

        let result: Result<[String: Any], Error>
        if autoFill {
            result = await callback.authenticateWithAutoFill(window: MockASPresentationAnchor())
        } else {
            result = await callback.authenticate(window: MockASPresentationAnchor())
        }
        return AllowCredentialsRun(requests: requests, result: result, hiddenValueCallback: hiddenValueCallback)
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateAppliesSignedByteAllowCredentialsToPlatformAndSecurityKeyRequests() async {
        let run = await runCallbackWithRealFido(allowCredentialIDs: Self.signedAllowCredentialIDs, autoFill: false)

        XCTAssertEqual(run.requests.count, 2, "Both platform and security-key requests should be built by default")
        XCTAssertNotNil(run.platformRequest, "Platform assertion request was not created")
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), Self.allowCredentialBytes)
        XCTAssertEqual(run.securityKeyRequest?.allowedCredentials.map(\.credentialID), Self.allowCredentialBytes)
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillAppliesSignedByteAllowCredentialsToPlatformRequest() async {
        let run = await runCallbackWithRealFido(allowCredentialIDs: Self.signedAllowCredentialIDs, autoFill: true)

        XCTAssertEqual(run.requests.count, 1, "Autofill-assisted authentication must build exactly one request")
        XCTAssertNotNil(run.platformRequest, "Platform assertion request was not created")
        XCTAssertNil(run.securityKeyRequest, "Autofill-assisted authentication must not build a security-key request")
        XCTAssertEqual(run.platformRequest?.allowedCredentials.map(\.credentialID), Self.allowCredentialBytes)
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateReportsEmptyAllowCredentialIDWithoutStartingCeremony() async {
        // An empty `[Int]` id is rendered as an empty string by the callback, which is not a valid credential ID.
        let run = await runCallbackWithRealFido(allowCredentialIDs: [[]], autoFill: false)

        XCTAssertTrue(run.requests.isEmpty, "No request should be created for an undecodable allowCredentials id")
        guard case .failure(let error) = run.result else {
            XCTFail("Expected FidoError.missingParameters, got \(run.result)")
            return
        }
        XCTAssertEqual(error as? FidoError, Self.invalidAllowCredentialsError)
        XCTAssertEqual(run.hiddenValueCallback.value,
                       "ERROR::UnknownError:Missing parameters: allowCredentials contains an id that is not valid base64")
    }

    @MainActor
    func testFidoAuthenticationCallbackAuthenticateWithAutoFillReportsEmptyAllowCredentialIDWithoutStartingCeremony() async {
        let run = await runCallbackWithRealFido(allowCredentialIDs: [[]], autoFill: true)

        XCTAssertTrue(run.requests.isEmpty, "No request should be created for an undecodable allowCredentials id")
        guard case .failure(let error) = run.result else {
            XCTFail("Expected FidoError.missingParameters, got \(run.result)")
            return
        }
        XCTAssertEqual(error as? FidoError, Self.invalidAllowCredentialsError)
        XCTAssertEqual(run.hiddenValueCallback.value,
                       "ERROR::UnknownError:Missing parameters: allowCredentials contains an id that is not valid base64",
                       "A failure that is not a cancellation must still be reported on the mediated path")
    }

    // MARK: - Out-of-Range Byte Array Tests

    private struct ExcludeCredentialsRun {
        let requests: [ASAuthorizationRequest]
        let result: Result<[String: Any], Error>
        let hiddenValueCallback: HiddenValueCallback
    }

    /// Runs the callback's `register(window:)` against a real `Fido` without system UI and returns the captured requests.
    /// The pending ceremony is completed from the capture hook so that the call returns.
    @MainActor
    private func runRegistrationCallbackWithRealFido(excludeCredentialIDs: [[Int]]) async -> ExcludeCredentialsRun {
        let callback = FidoRegistrationCallback()
        let data: [String: Any] = [
            FidoConstants.FIELD_CHALLENGE: "IrmRP2U3shw3plwrICzAkw/yupRI60s2dnGhfwExd/o=",
            FidoConstants.FIELD_RELYING_PARTY_NAME: "Example Corp",
            FidoConstants.FIELD_RELYING_PARTY_ID_INTERNAL: "example.com",
            FidoConstants.FIELD_USER_ID: "testuser",
            FidoConstants.FIELD_USER_NAME: "janedoe",
            FidoConstants.FIELD_DISPLAY_NAME: "Jane Doe",
            FidoConstants.FIELD_PUB_KEY_CRED_PARAMS_INTERNAL: [
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ALG: Int64(-7)]
            ],
            FidoConstants.FIELD_EXCLUDE_CREDENTIALS_INTERNAL: excludeCredentialIDs.map { id -> [String: Any] in
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: id]
            }
        ]
        callback.initValue(name: FidoConstants.FIELD_DATA, value: data)

        let hiddenValueCallback = HiddenValueCallback()
        hiddenValueCallback.initValue(name: JourneyConstants.id, value: FidoConstants.WEB_AUTHN_OUTCOME)
        callback.journey = Journey.createJourney()
        callback.continueNode = MockContinueNode(callbacks: Callbacks([hiddenValueCallback]))

        let fido = NoUIFido()
        callback.fido = fido
        var requests: [ASAuthorizationRequest] = []
        fido.testRequestCapture = { [unowned fido] request in
            requests.append(request)
            let completion = fido.completion
            fido.completion = nil
            completion?(.failure(FidoError.canceled))
        }

        let result = await callback.register(window: MockASPresentationAnchor())
        return ExcludeCredentialsRun(requests: requests, result: result, hiddenValueCallback: hiddenValueCallback)
    }

    func testFidoAuthenticationCallbackKeepsEntryWithoutIDWhenAByteValueIsOutOfRange() {
        let callback = FidoAuthenticationCallback()
        callback.initValue(name: FidoConstants.FIELD_DATA, value: [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_ALLOW_CREDENTIALS_INTERNAL: [
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: [1, 2]],
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: [3, 256]]
            ]
        ] as [String: Any])

        // The out-of-range entry stays in the list without an `id`, so no entry is dropped.
        let allowCredentials = callback.publicKeyCredentialRequestOptions[FidoConstants.FIELD_ALLOW_CREDENTIALS] as? [[String: Any]]
        XCTAssertEqual(allowCredentials?.count, 2)
        XCTAssertEqual(allowCredentials?.first?[FidoConstants.FIELD_ID] as? String, "AQI=")
        XCTAssertNil(allowCredentials?.last?[FidoConstants.FIELD_ID])
    }

    func testFidoRegistrationCallbackKeepsEntryWithoutIDWhenAByteValueIsOutOfRange() {
        let callback = FidoRegistrationCallback()
        callback.initValue(name: FidoConstants.FIELD_DATA, value: [
            FidoConstants.FIELD_CHALLENGE: "someChallenge",
            FidoConstants.FIELD_EXCLUDE_CREDENTIALS_INTERNAL: [
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: [1, 2]],
                [FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY, FidoConstants.FIELD_ID: [3, -129]]
            ]
        ] as [String: Any])

        // The out-of-range entry stays in the list without an `id`, so no entry is dropped.
        let excludeCredentials = callback.publicKeyCredentialCreationOptions[FidoConstants.FIELD_EXCLUDE_CREDENTIALS] as? [[String: Any]]
        XCTAssertEqual(excludeCredentials?.count, 2)
        XCTAssertEqual(excludeCredentials?.first?[FidoConstants.FIELD_ID] as? String, "AQI=")
        XCTAssertNil(excludeCredentials?.last?[FidoConstants.FIELD_ID])
    }

    @MainActor
    func testFidoAuthenticationCallbackFailsBeforeAnyRequestWhenAnAllowCredentialByteIsOutOfRange() async {
        for autoFill in [false, true] {
            // The same options with every byte in range build a request, so each failure below is caused by the one bad value.
            let control = await runCallbackWithRealFido(allowCredentialIDs: [[1, 2], [3, 255]], autoFill: autoFill)
            XCTAssertFalse(control.requests.isEmpty, "Options with every byte in range must build a request (autoFill \(autoFill))")

            // 256 and -129 are the nearest values outside -128...255.
            for outOfRange in [256, -129] {
                let context = "value \(outOfRange), autoFill \(autoFill)"
                let run = await runCallbackWithRealFido(allowCredentialIDs: [[1, 2], [3, outOfRange]], autoFill: autoFill)

                XCTAssertTrue(run.requests.isEmpty, "No request may be built (\(context))")
                guard case .failure(let error) = run.result, case DecodingError.keyNotFound(let key, _) = error else {
                    XCTFail("Expected the options to fail to decode for the missing id, got \(run.result) (\(context))")
                    continue
                }
                XCTAssertEqual(key.stringValue, FidoConstants.FIELD_ID, context)
                XCTAssertTrue(run.hiddenValueCallback.value.starts(with: "ERROR::UnknownError:"),
                              "The failure must be reported to the server as an unknown error, got '\(run.hiddenValueCallback.value)' (\(context))")
            }
        }
    }

    @MainActor
    func testFidoRegistrationCallbackFailsBeforeAnyRequestWhenAnExcludeCredentialByteIsOutOfRange() async {
        // The same options with every byte in range build a request, so each failure below is caused by the one bad value.
        let control = await runRegistrationCallbackWithRealFido(excludeCredentialIDs: [[1, 2], [3, 255]])
        XCTAssertFalse(control.requests.isEmpty, "Options with every byte in range must build a request")

        // 256 and -129 are the nearest values outside -128...255.
        for outOfRange in [256, -129] {
            let context = "value \(outOfRange)"
            let run = await runRegistrationCallbackWithRealFido(excludeCredentialIDs: [[1, 2], [3, outOfRange]])

            XCTAssertTrue(run.requests.isEmpty, "No request may be built (\(context))")
            guard case .failure(let error) = run.result, case DecodingError.keyNotFound(let key, _) = error else {
                XCTFail("Expected the options to fail to decode for the missing id, got \(run.result) (\(context))")
                continue
            }
            XCTAssertEqual(key.stringValue, FidoConstants.FIELD_ID, context)
            XCTAssertTrue(run.hiddenValueCallback.value.starts(with: "ERROR::UnknownError:"),
                          "The failure must be reported to the server as an unknown error, got '\(run.hiddenValueCallback.value)' (\(context))")
        }
    }
}
