//
//  FidoAuthenticationCollector.swift
//  Fido
//
//  Copyright (c) 2025 - 2026 Ping Identity Corporation. All rights reserved.
//
//  This software may be modified and distributed under the terms
//  of the MIT license. See the LICENSE file for details.
//


import Foundation
import PingDavinciPlugin
import PingLogger
#if canImport(UIKit)
import UIKit
#endif
import AuthenticationServices
import PingOrchestrate
import PingCommons

/// A collector for FIDO authentication within a DaVinci flow.
public class FidoAuthenticationCollector: AbstractFidoCollector, Closeable, @unchecked Sendable {
    
    /// Resets the collector's state by clearing the assertion value and any recorded error code.
    public func close() {
        self.assertionValue = nil
        self.errorCode = nil
    }
    
    /// The public key credential request options provided by the server.
    public var publicKeyCredentialRequestOptions: [String: Any] = [:]
    /// The assertion value constructed after a successful authentication. This value is sent to the server.
    public var assertionValue: [String: Any]?
    
    /// Initializes a new Fido authentication collector.
    ///
    /// - Parameter json: The JSON payload from the server that includes the Fido authentication options.
    /// - Throws: An error if the required `publicKeyCredentialRequestOptions` parameter is missing from the JSON.
    required public init(with json: [String : Any]) {
        super.init(with: json)
        logger.d("Initializing Fido authentication collector")
        guard let options = json[FidoConstants.FIELD_PUBLIC_KEY_CREDENTIAL_REQUEST_OPTIONS] as? [String: Any] else {
            logger.e("Missing \(FidoConstants.FIELD_PUBLIC_KEY_CREDENTIAL_REQUEST_OPTIONS)", error: nil)
            return
        }
        self.publicKeyCredentialRequestOptions = self.transform(options)
        logger.d("Fido authentication collector initialized with request options")
    }
    
    /// The payload to be sent to the DaVinci server.
    ///
    /// Returns an empty dictionary when a FIDO error has occurred (non-nil sentinel so
    /// `Collectors.eventType()` picks up this collector and the `actionKey` error path fires).
    /// Returns `nil` when no FIDO operation has been completed yet.
    override public func payload() -> [String: Any]? {
        if errorCode != nil {
            return [:]
        }
        guard let assertionValue = assertionValue else {
            logger.d("No assertion value available, returning null payload")
            return nil
        }
        logger.d("Returning assertion payload for Fido authentication")
        return [FidoConstants.FIELD_ASSERTION_VALUE: assertionValue]
    }
    
    
    /// Initiates the FIDO authentication process using async/await.
    ///
    /// This method uses the `fido.authenticate` method to perform the authentication ceremony.
    /// On success, it constructs and stores the `assertionValue`, then returns it.
    ///
    /// Every binary field of the `assertionValue` (`id`, `rawId`, `clientDataJSON`,
    /// `authenticatorData`, `signature`, `userHandle`) is encoded as base64url without padding.
    /// The `userHandle` key is omitted when the authenticator returns none, and
    /// `authenticatorAttachment` reports the type of the authenticator that was used.
    /// - Parameters:
    ///   - window: The `ASPresentationAnchor` to present the FIDO UI.
    ///   - preferImmediatelyAvailableCredentials: When `true`, restricts the ceremony to
    ///     credentials already present on this device — no QR / nearby-device fallback is
    ///     shown, and the call fails (cancelled) when no local passkey exists. Defaults to
    ///     `false`, preserving the existing full sign-in behavior.
    /// - Returns: A dictionary representing the `assertionValue`.
    /// - Throws: An error if the authentication process fails or the response is invalid.
    @MainActor
    public func authenticate(window: ASPresentationAnchor, preferImmediatelyAvailableCredentials: Bool = false) async -> Result<[String: Any], Error> {
        logger.d("Starting FIDO authentication (async Result)")

        do {
            // 1. Wrap the closure-based fido.authenticate in a continuation
            //    This still throws internally within the 'do' block if the continuation resumes with an error.
            let response: [String: Any] = try await withUnsafeThrowingContinuation { continuation in
                // Pass the workflow logger so the underlying ASAuthorization ceremony
                // emits log messages through the same logger as the surrounding flow.
                fido.authenticate(options: publicKeyCredentialRequestOptions, window: window, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials, logger: logger) { [continuation] result in
                    Task {
                        await MainActor.run {
                            nonisolated(unsafe) let sendableResult = result
                            continuation.resume(with: sendableResult) // Resume with the Result<[String: Any>, Error>
                        }
                    }
                }
            }
            
            // 2. Process the successful response data extraction
            logger.d("FIDO authentication successful, building assertionValue object...")
            
            guard let signatureData = response[FidoConstants.FIELD_SIGNATURE] as? Data,
                  let clientData = response[FidoConstants.FIELD_CLIENT_DATA_JSON] as? Data,
                  let authenticatorData = response[FidoConstants.FIELD_AUTHENTICATOR_DATA] as? Data,
                  let credIDData = response[FidoConstants.FIELD_RAW_ID] as? Data,
                  let userHandleData = response[FidoConstants.FIELD_USER_HANDLE] as? Data else {
                
                let error = FidoError.invalidResponse
                logger.e(error.localizedDescription, error: error)
                let transformedError = self.handleError(error: error)
                return .failure(transformedError) // Return failure with transformed error
            }
            
            // 3. Construct the assertionValue payload
            //    Every binary field sent to the server is base64url without padding.
            //    The attachment is the one reported by the authenticator ceremony; it falls back to
            //    "platform" only when the response does not include one.
            let authenticatorAttachment = response[FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT] as? String ?? FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT_PLATFORM
            var assertionResponse: [String: Any] = [
                FidoConstants.FIELD_AUTHENTICATOR_DATA: authenticatorData.base64URLEncodedString(),
                FidoConstants.FIELD_CLIENT_DATA_JSON: clientData.base64URLEncodedString(),
                FidoConstants.FIELD_SIGNATURE: signatureData.base64URLEncodedString()
            ]
            // The user handle is the raw user ID bytes stored at registration, not text, so it is encoded
            // as bytes rather than interpreted as a string. The key is left out when the authenticator
            // returned no handle, instead of sending an empty value.
            if !userHandleData.isEmpty {
                assertionResponse[FidoConstants.FIELD_USER_HANDLE] = userHandleData.base64URLEncodedString()
            }
            // `id` and `rawId` carry the same value because both are the credential ID, in the same encoding.
            let newAssertionValue: [String: Any] = [
                FidoConstants.FIELD_ID: credIDData.base64URLEncodedString(),
                FidoConstants.FIELD_RAW_ID: credIDData.base64URLEncodedString(),
                FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT: authenticatorAttachment,
                FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY,
                FidoConstants.FIELD_RESPONSE: assertionResponse
            ]
            
            logger.d("assertionValue object created successfully")
            self.errorCode = nil
            self.assertionValue = newAssertionValue // Store the value (side effect)
            
            // 4. Return success with the constructed assertionValue
            return .success(newAssertionValue)
            
        } catch {
            // 5. Handle any error caught from the continuation
            logger.e("FIDO authentication failed", error: error)
            let transformedError = self.handleError(error: error)
            return .failure(transformedError) // Return failure with transformed error
        }
    }
    
    /// Transforms the FIDO authentication request options from the server to the format expected by the `ASAuthorization` framework.
    ///
    /// This involves converting byte arrays for `challenge` and `allowCredentials` IDs to Base64 encoded strings.
    ///
    /// A byte array with a value outside -128...255 is left as it is. `Fido.authenticate` then fails to
    /// decode the options, so no ceremony runs with a changed challenge or credential list.
    /// - Parameter input: The dictionary of options received from the server.
    /// - Returns: A transformed dictionary of options.
    private func transform(_ input: [String: Any]) -> [String: Any] {
        logger.d("Transforming FIDO authentication request options")
        var output = input
        
        if let challenge = output[FidoConstants.FIELD_CHALLENGE] as? [Int],
           let data = Data(serverBytes: challenge) {
            output[FidoConstants.FIELD_CHALLENGE] = data.base64EncodedString()
        }
        
        // Handle timeout field
        if let timeout = output[FidoConstants.FIELD_TIMEOUT] as? Int {
            output[FidoConstants.FIELD_TIMEOUT] = timeout
        }
        
        if let allowCredentials = output[FidoConstants.FIELD_ALLOW_CREDENTIALS] as? [[String: Any]] {
            let updatedCredentials = allowCredentials.map { credential -> [String: Any] in
                var newCredential = credential
                if let id = newCredential[FidoConstants.FIELD_ID] as? [Int],
                   let data = Data(serverBytes: id) {
                    newCredential[FidoConstants.FIELD_ID] = data.base64EncodedString()
                }
                return newCredential
            }
            output[FidoConstants.FIELD_ALLOW_CREDENTIALS] = updatedCredentials
        }
        
        logger.d("FIDO authentication request options transformed successfully")
        return output
    }
}

