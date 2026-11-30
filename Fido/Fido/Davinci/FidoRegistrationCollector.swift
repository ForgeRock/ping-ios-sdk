//
//  FidoRegistrationCollector.swift
//  Fido
//
//  Copyright (c) 2025 - 2026 Ping Identity Corporation. All rights reserved.
//
//  This software may be modified and distributed under the terms
//  of the MIT license. See the LICENSE file for details.
//

import Foundation
import PingLogger
#if canImport(UIKit)
import UIKit
#endif
import AuthenticationServices
import PingDavinciPlugin
import PingOrchestrate
import PingCommons

/// A collector for FIDO registration within a DaVinci flow.
public class FidoRegistrationCollector: AbstractFidoCollector, Closeable, @unchecked Sendable {
    
    /// Resets the collector's state by clearing the attestation value and any recorded error code.
    public func close() {
        self.attestationValue = nil
        self.errorCode = nil
    }
    
    /// The public key credential creation options provided by the server.
    public var publicKeyCredentialCreationOptions: [String: Any] = [:]
    /// The attestation value constructed after a successful registration. This value is sent to the server.
    public var attestationValue: [String: Any]?
    
    /// Initializes a new FIDO registration collector.
    ///
    /// - Parameter json: The JSON payload from the server that includes the FIDO registration options.
    /// - Throws: An error if the required `publicKeyCredentialCreationOptions` parameter is missing from the JSON.
    required public init(with json: [String : Any]) {
        super.init(with: json)
        logger.d("Initializing FIDO registration collector")
        guard let options = json[FidoConstants.FIELD_PUBLIC_KEY_CREDENTIAL_CREATION_OPTIONS] as? [String: Any] else {
            logger.e("Missing \(FidoConstants.FIELD_PUBLIC_KEY_CREDENTIAL_CREATION_OPTIONS)", error: nil)
            return
        }
        self.publicKeyCredentialCreationOptions = self.transform(options)
        logger.d("FIDO registration collector initialized with creation options")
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
        guard let attestationValue = attestationValue else {
            logger.d("No attestation value available, returning null payload")
            return nil
        }
        logger.d("Returning attestation payload for FIDO registration")
        return [FidoConstants.FIELD_ATTESTATION_VALUE: attestationValue]
    }
    
    
    /// Initiates the FIDO registration process using async/await.
    ///
    /// This method uses the `fido.register` method to perform the registration ceremony.
    /// On success, it constructs and stores the `attestationValue`, then returns it.
    ///
    /// The `user.id` supplied by DaVinci is registered with the authenticator as raw bytes.
    /// Every binary field of the `attestationValue` (`id`, `rawId`, `clientDataJSON`,
    /// `attestationObject`) is encoded as base64url without padding, and
    /// `authenticatorAttachment` reports the type of the authenticator that was used.
    /// - Parameter window: The `ASPresentationAnchor` to present the FIDO UI.
    /// - Returns: A dictionary representing the `attestationValue`.
    /// - Throws: An error if the registration process fails or the response is invalid.
    @MainActor
    public func register(window: ASPresentationAnchor) async -> Result<[String: Any], Error> {
        logger.d("Starting FIDO registration (async Result)")
        
        do {
            // 1. Wrap the closure-based fido.register in a continuation
            //    This still throws internally within the 'do' block if the continuation resumes with an error.
            let response: [String: Any] = try await withUnsafeThrowingContinuation { continuation in
                // Pass the workflow logger so the underlying ASAuthorization ceremony
                // emits log messages through the same logger as the surrounding flow.
                // `.base64` is always passed: DaVinci delivers `user.id` as a signed byte array, `transform`
                // renders it as a base64 string for the local options, and the authenticator must be given
                // the original raw bytes. Registering the string's UTF-8 text instead would store a different
                // user ID, which cannot be changed once the credential exists.
                fido.register(options: publicKeyCredentialCreationOptions, window: window, userIDEncoding: .base64, logger: logger) { [continuation] result in
                    Task {
                        await MainActor.run {
                            nonisolated(unsafe) let sendableResult = result
                            continuation.resume(with: sendableResult) // Resume with the Result<[String: Any>, Error>
                        }
                    }
                }
            }
            
            // 2. Process the successful response data extraction
            logger.d("FIDO registration successful, building attestationValue object...")
            
            guard let rawIdData = response[FidoConstants.FIELD_RAW_ID] as? Data,
                  let clientDataJSONData = response[FidoConstants.FIELD_CLIENT_DATA_JSON] as? Data,
                  let attestationObjectData = response[FidoConstants.FIELD_ATTESTATION_OBJECT] as? Data else {
                
                let error = FidoError.invalidResponse
                logger.e(error.localizedDescription, error: error)
                let transformedError = self.handleError(error: error)
                return .failure(transformedError) // Return failure with transformed error
            }
            
            // 3. Construct the attestationValue payload
            //    Every binary field sent to the server is base64url without padding. `id` and `rawId`
            //    carry the same value because both are the credential ID, in the same encoding.
            //    The attachment is the one reported by the authenticator ceremony; it falls back to
            //    "platform" only when the response does not include one.
            let authenticatorAttachment = response[FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT] as? String ?? FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT_PLATFORM
            let newAttestationValue: [String: Any] = [
                FidoConstants.FIELD_ID: rawIdData.base64URLEncodedString(),
                FidoConstants.FIELD_TYPE: FidoConstants.FIELD_PUB_KEY,
                FidoConstants.FIELD_RAW_ID: rawIdData.base64URLEncodedString(),
                FidoConstants.FIELD_AUTHENTICATOR_ATTACHMENT: authenticatorAttachment,
                FidoConstants.FIELD_RESPONSE: [
                    FidoConstants.FIELD_CLIENT_DATA_JSON: clientDataJSONData.base64URLEncodedString(),
                    FidoConstants.FIELD_ATTESTATION_OBJECT: attestationObjectData.base64URLEncodedString()
                ]
            ]
            
            logger.d("attestationValue object created successfully")
            self.errorCode = nil
            self.attestationValue = newAttestationValue // Store the value (side effect)
            
            // 4. Return success with the constructed attestationValue
            return .success(newAttestationValue)
            
        } catch {
            // 5. Handle any error caught from the continuation
            logger.e("FIDO registration failed", error: error)
            let transformedError = self.handleError(error: error)
            return .failure(transformedError) // Return failure with transformed error
        }
    }
    
    // MARK: - Private Transform
    
    /// Transforms the FIDO registration request options from the server to the format expected by the `ASAuthorization` framework.
    ///
    /// This involves converting byte arrays for `user.id`, `challenge`, and `excludeCredentials` IDs to Base64 encoded strings.
    ///
    /// The output is the format of the local options consumed by `Fido.register` (standard base64 with
    /// padding), not the format sent back to the server, which is base64url without padding.
    /// - Parameter input: The dictionary of options received from the server.
    /// - Returns: A transformed dictionary of options.
    private func transform(_ input: [String: Any]) -> [String: Any] {
        logger.d("Transforming FIDO registration creation options")
        var output = input
        
        if let user = output[FidoConstants.FIELD_USER] as? [String: Any] {
            if let userId = user[FidoConstants.FIELD_ID] as? [Int] {
                var newUser = user
                // Server byte arrays arrive as signed values (-128...127) from Journey, or unsigned
                // values (0...255) from other serializers. `UInt8(truncatingIfNeeded:)` takes the low
                // 8 bits of either form (-13 → 0xF3, 200 → 0xC8) without trapping; the previous
                // `UInt8(bitPattern: Int8($0))` conversion trapped on unsigned values of 128...255.
                let data = Data(userId.map { UInt8(truncatingIfNeeded: $0) })
                newUser[FidoConstants.FIELD_ID] = data.base64EncodedString()
                output[FidoConstants.FIELD_USER] = newUser
            }
        }
        
        if let challenge = output[FidoConstants.FIELD_CHALLENGE] as? [Int] {
            let data = Data(challenge.map { UInt8(truncatingIfNeeded: $0) })
            output[FidoConstants.FIELD_CHALLENGE] = data.base64EncodedString()
        }
        
        // Handle timeout field - use default if not provided
        if let timeout = output[FidoConstants.FIELD_TIMEOUT] as? Int {
            output[FidoConstants.FIELD_TIMEOUT] = timeout
        } else {
            output[FidoConstants.FIELD_TIMEOUT] = FidoConstants.DEFAULT_TIMEOUT
        }
        
        if let excludeCredentials = output[FidoConstants.FIELD_EXCLUDE_CREDENTIALS] as? [[String: Any]] {
            let updatedCredentials = excludeCredentials.map { credential -> [String: Any] in
                var newCredential = credential
                if let id = newCredential[FidoConstants.FIELD_ID] as? [Int] {
                    let data = Data(id.map { UInt8(truncatingIfNeeded: $0) })
                    newCredential[FidoConstants.FIELD_ID] = data.base64EncodedString()
                }
                return newCredential
            }
            output[FidoConstants.FIELD_EXCLUDE_CREDENTIALS] = updatedCredentials
        }
        
        logger.d("FIDO registration creation options transformed successfully")
        return output
    }
}
