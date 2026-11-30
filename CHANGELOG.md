## [UNRELEASED]
#### Added
- Added WebAuthn Conditional UI (autofill-assisted passkey sign-in) support to `PingFido`: `Fido.authenticateWithAutoFill(options:window:logger:completion:)` performs an `ASAuthorizationController.performAutoFillAssistedRequests()` ceremony, and `Fido.cancel()` cancels or supersedes an in-flight ceremony. `FidoAuthenticationCallback` gained a matching `authenticateWithAutoFill(window:)`, plus `isConditionalMediationRequested`/`isManualButtonEnabled` parsed from the server's `mediation`/`conditional`/`manualButtonEnabled` metadata fields, and `cancel()` (on `FidoCallback`) to tear down a listener on teardown. The app's UI layer is still responsible for setting `UITextContentType.username` on the relevant text field [SDKS-4575]
- Added RFC 9396 (Rich Authorization Requests) support to `PingOidc`. `Token.authorizationDetails` exposes the granted details. Typed details can be set config-wide (`OidcClientConfig.authorizationDetails`), per call (`OidcClient.generateAuthorizeUrl(authorizationDetails:)`) or per login (`OidcOptions.authorizationDetails`), and are sent in the PAR POST body when PAR is enabled. A raw `authorization_details` string in `OidcOptions.additionalParameters` or `customParams` is still forwarded when no typed details are set. A malformed `authorization_details` in a token response keeps the token without details and logs a warning [SDKS-5423, SDKS-5425]
- Added `OAuthAuthorizationError`, the `cause` of `OidcError.authorizeError` for OAuth2 error redirects such as `access_denied`, and `OidcClient.extractOAuthError(from:)` to parse it [SDKS-5425]
- The authorization callback now validates the returned `state` (RFC 6749 §10.12) before surfacing an error redirect. A mismatch or missing `state` throws `OidcError.authorizeError` [SDKS-5425]
- A PAR response whose `expires_in` is missing, non-numeric, non-positive or at most 30 seconds now logs a warning [SDKS-5423]
- The callback `state` is read from the query string or the fragment, so `response_mode=fragment` error redirects are validated and surfaced correctly [SDKS-5425]
- Added `DeviceBindingConfig.logger`. `bind` and `sign` seed it from the Journey workflow logger before the configuration closure runs and propagate it to the authenticator configuration, so device binding operations log through the app's configured logger. A logger the app sets in the closure, or on its own `authenticatorConfig`, takes precedence [SDKS-4764]

#### Fixed

- Fixed `PushNotification.isExpired` calculating expiry from the local creation time instead of the server send time (`sentAt`); notifications without a send time fall back to the creation time with unchanged behaviour [SDKS-5490]
- Fixed a `state` override passed via `OidcOptions.additionalParameters` or `customParams` being sent twice on the standard flow and never reaching the PAR body. It is now sent once [SDKS-5425]
- Fixed a `state` or `authorization_details` entry in `OidcClientConfig.additionalParameters` being sent twice (next to the generated state) on the standard flow; it is now sent once, and the callback is validated against a config-level `state` [SDKS-5425]
- `Journey.journeyUser()` now returns a user whose `token()` can complete on a restored session (it previously failed with "No AuthCode is available."); the DaVinci `daVinciUser()` fallback reports an actionable error message [SDKS-5423]
- Fixed literal `+` characters in query and form parameter values being decoded as spaces by the server; `URLSessionHttpRequest` now RFC 3986-encodes query and form values (e.g. `+` as `%2B`) and renders `nil`-valued items as `name=` [SDKS-5423]
- Fixed `PingFido` DaVinci registration storing the user ID as the UTF-8 text of its base64 form instead of the raw bytes, and the authentication collector returning the user handle as UTF-8 text, so passkeys now interoperate with browser-created passkeys on the same DaVinci FIDO2 policy [SDKS-5531]
- Fixed DaVinci 4XX responses with `code: "timedOut"` (a polling challenge that exhausted all retries) returning an unrecoverable `FailureNode`. They now return a recoverable `ErrorNode` carrying the server message and status, matching the Android SDK. `code: 1999` and `code: "requestTimedOut"` still return a `FailureNode`. **Behavior change:** apps that handle this timeout in a `FailureNode` branch must now handle it in an `ErrorNode` branch; nothing fails at compile time. `ErrorNode.continueNode` returns the polling form, so an app that renders it unconditionally will re-poll and resubmit after the timeout [SDKS-5095]
- Fixed `Fido.authenticate` applying `allowCredentials` only to the security-key request, and `Fido.authenticateWithAutoFill` not applying it at all. The passkey (platform) assertion request now carries the list in the default, `preferImmediatelyAvailableCredentials` and autofill-assisted ceremonies, so the system no longer offers passkeys the server did not list. **Behavior change:** an `allowCredentials` entry whose `id` is not valid base64 now fails both calls with `FidoError.missingParameters` before any system UI is shown (the security-key request previously dropped such entries, and `authenticateWithAutoFill` did not read the list), and `id` values are accepted as base64 or base64url, padded or unpadded [SDKS-5623]
- Fixed `Fido.register` invoking its completion before cleaning up ceremony state on its early-failure paths (invalid challenge, invalid `user.id`, no suitable authenticator), so a completion that synchronously starts a new ceremony no longer has its state wiped [SDKS-5623]
- Fixed a crash when a FIDO registration or authentication payload contains byte-array values of 128...255 (in `challenge`, `user.id`, `allowCredentials`/`excludeCredentials` ids), in both the Journey callbacks and the DaVinci collectors. Values outside the signed range are now decoded by their low 8 bits, so both signed and unsigned byte serializations are accepted [SDKS-5623]

#### Changed

- `PushError` now includes `notificationExpired`; exhaustive `switch` statements over `PushError` must handle the new case. Approving or denying an expired notification now throws locally instead of being rejected by the server with HTTP 400 [SDKS-5490]
- `OidcClientConfig.buildAuthorizeParams(pkce:extraParameters:onParam:)` is now `throws`; callers need `try` [SDKS-5423, SDKS-5425]
- A raw `authorization_details` in `OidcClient.generateAuthorizeUrl(customParams:)` is now sent once, in the PAR POST body when PAR is enabled (it previously went onto the front-channel URL only). When typed `authorizationDetails` are also passed, the typed value wins and a warning is logged [SDKS-5423]
- `PingFido` DaVinci `attestationValue` and `assertionValue` now encode `rawId` as base64url without padding, `assertionValue.authenticatorAttachment` reports the real authenticator type (it was always `platform`), and the `userHandle` key is omitted when the authenticator returns none [SDKS-5531]
- **Behavior change:** DaVinci passkeys created with earlier SDK versions keep their previous user ID, which cannot be changed. The authentication collector now returns the `userHandle` as base64url of the raw bytes, so signing in with one of those passkeys may fail the server's user handle check. Affected users must delete the old passkey and register it again; apps should detect a failed passkey sign-in and prompt for re-registration [SDKS-5531]
- `Fido.register(options:window:userIDEncoding:logger:completion:)` has a new `userIDEncoding` parameter that defaults to the previous behavior [SDKS-5531]
- `PingBinding` now declares `PingOrchestrate` and `PingLogger` as direct dependencies in `Package.swift` and `PingBinding.podspec`. Both were already resolved transitively through `PingJourneyPlugin` [SDKS-4764]

## [2.2.0]

#### Added

- Added new `PingRecognize` module for PingOne Recognize biometric authentication (enrollment and authentication) [P1RECMOB-3663]
- Added new `PingOneMFA` module wrapping the native PingOne MFA SDK (`PingOneSDK`)
- Added `MobilePairingCollector` to support pairing with PingOne [P14C-91504]
- Added `ImageCollector` to support image display in DaVinci forms [SDKS-5143]
- Added `MetadataCollector` for the DaVinci SDK Connector pause/resume model [SDKS-5142]
- Added `trigger` and `isAutomatic` to the DaVinci FIDO collectors [SDKS-4552]
- Added Facebook Limited Login support in `PingExternalIdPFacebook` [SDKS-5160, SDKS-5161, SDKS-5162]
- Added present-only launch mode to `BrowserLauncher` via `browserMode: .custom` [SDKS-5357]
- Added `OidcError.configurationError` for configurations with neither a usable `discoveryEndpoint` nor `openId` [SDKS-5301]
- Added opt-in commercial device-model-name resolution to `DeviceProfileCallback` via `PlatformCollector(includeModelName: true)`; the default `PlatformCollector()` payload is unchanged. See the `DeviceProfile` README for upgrade notes [SDKS-5275]

#### Updated

- Redesigned the PingExample sample app with a shared design system [SDKS-5054]
- Updated `facebook-ios-sdk` dependency to 18.1.0 [SDKS-5160]
- `oidc.discoveryEndpoint` in the unified JSON configuration is now optional when `oidc.openId` is supplied [SDKS-5301]

#### Fixed

- Fixed FIDO registration/authentication not launching automatically when the DaVinci form's `trigger` is not `BUTTON` [SDKS-4552]
- Fixed FIDO2 client-side WebAuthn errors (cancellation, timeout, etc.) not routing to the DaVinci error branch [SDKS-4478]
- Fixed `OidcWebClient` `.authSession` and `.ephemeralAuthSession` not completing for Universal Link (https) redirect URIs [SDKS-5239]
- Fixed `OidcWebClient.authorize()` collapsing `FailureNode.cause` to `.unknown` [SDKS-5295]
- Restored support for supplying `OidcClientConfig.openId` directly (no-discovery mode), as in 2.0.0 [SDKS-5301]
- Fixed the async `OidcClient.generateAuthorizeUrl(customParams:)` silently skipping PAR when called before `oidcInitialize()` [SDKS-5403]
- Fixed 5xx AM responses with a parseable error body being misclassified as `FailureNode` instead of `ErrorNode` [SDKS-5358]
- Fixed `Journey.start(backchannelUri:)` not rejecting whitespace-only `authIndexType`/`authIndexValue` [SDKS-5359]
- Fixed `QRCodeCollector` not preserving the complete QR code data URI in `content` [SDKS-5299]
- Fixed `swift build` (macOS) failing in `PingOidc` on non-iOS platforms [SDKS-5443]

#### Changed

- `PingJourney` no longer hard-depends on `PingDeviceProfile` — apps using the Device Profile Collector node must add `PingDeviceProfile` to their `Package.swift` or `Podfile` [SDKS-5443]
- `CallbackRegistry.callback(from:)` now logs when a callback type has no registered handler [SDKS-5443]
- A blank `oidc.discoveryEndpoint` with no `oidc.openId` now fails at parse time instead of at first use [SDKS-5301]
- `OidcError` now includes `configurationError`; exhaustive `switch` statements over `OidcError` must handle the new case [SDKS-5301]
- `OidcClientConfig.oidcInitialize()` cancellation is now isolated per caller, so cancelling one caller no longer cancels a shared discovery operation for other callers [SDKS-5301]
- `SubmitCollector`, `FlowCollector`, and `MetadataCollector` now expose `actionKey` via the new `ActionKeyProvider` protocol [SDKS-5290]

## [2.1.1]
#### Added
- Added support for Xcode 27 and iOS 27 [SDKS-5306]

#### Updated
- Updated `RecaptchaEnterprise` dependency to 18.9.1 for Xcode 27 / iOS 27 compatibility [SDKS-5306]

## [2.1.0]
#### Added
- Added OAuth 2.0 Device Authorization Grant (RFC 8628) support [SDKS-4785]
- Added Pushed Authorization Request (PAR) support for OIDC [SDKS-4235]
- Added unified JSON configuration support [SDKS-5066]
- Added `PollingCollector` for DaVinci flows [SDKS-4682]
- Added `QrCodeCollector` for DaVinci flows [SDKS-4680]
- Added `SingleCheckboxCollector` for DaVinci forms [SDKS-4920]
- Added `ReadOnlyTextCollector` for DaVinci forms [SDKS-4928]
- Added `RichContent` and `RichContentReplacement` types with rich text and embedded link support to `LabelCollector` [SDKS-4245]
- Added phone number extension support in `PhoneNumberCollector` [SDKS-4668]
- Added `PushError.pushNumberChallengeError` to surface a distinct failure for Push Number Challenge responses [SDKS-5115]
- Added `preferImmediatelyAvailableCredentials` option to FIDO authentication to restrict the ceremony to locally-available credentials only [SDKS-5212]
- Added `AuthMigration` module for migrating existing sessions from the legacy ForgeRock SDK [SDKS-4773]
- Added Page Node description, header, and footer support [SDKS-4762]
- Added AM/AIC backchannel authentication support to the `PingJourney` module via `Journey.start(backchannelUri:configure:)` [SDKS-5156]

#### Fixed
- Fixed permanent authentication failure after iCloud device migration caused by Secure Enclave key mismatch [SDKS-5172]
- Fixed `PingFido` WebAuthn registration ignoring the configured `displayName` during passkey creation [SDKS-5211]
- Fixed `PasswordCollector` not handling nested password policies [SDKS-4695]
- Fixed PIN verification during device binding registration [SDKS-5015]
- Fixed `Protect` collector being triggered multiple times within a flow [SDKS-4769]
- Fixed browser close and reset logic [SDKS-4717]
- Fixed Device Binding authenticators incorrectly reporting as supported on simulator [SDKS-4836]
- Fixed `DeviceBindingConfig` device name defaulting to the user-assigned name instead of the device model [SDKS-4850]
- Fixed `DefaultDeviceIdentifier` to reuse the legacy device identifier when available [SDKS-4630]
- Fixed Swift build failures — platform bump and `canImport` guards [SDKS-4916]
- Fixed FIDO ceremony logs not routing through the workflow logger [SDKS-4924]

## [2.0.0]
#### Added
- Added new `PingJourney` module [SDKS-3918]
- Added new `PingNetwork` module [SDKS-4496]
- Added new `PingDeviceClient` module [SDKS-4491]
- Added new `PingDeviceId` module [SDKS-4122]
- Added new `PingDeviceProfile` module [SDKS-4128]
- Added new `PingTamperDetector` module [SDKS-4366]
- Added new `PingJourneyPlugin` and `PingDavinciPlugin` modules [SDKS-4492]
- Added new `PingCommons` module [SDKS-4104]
- Added new `PingOath` module [SDKS-4100]
- Added new `PingPush` module [SDKS-4105]
- Added new `PingFido` module [SDKS-4137]
- Added new `PingBinding` module [SDKS-4117]
- Added new `PingReCaptchaEnterprise` module [SDKS-4440]
- Added support for core callbacks in the `PingJourney` module [SDKS-4060]
- Added support for native social login for Facebook, Google and Apple for AIC [SDKS-3898]
- Added migration mechanism for existing device binding data from the Legacy SDK to the new SDK [SDKS-4495]

#### Fixes
- Updated `PingStorage` module to allow multiple DaVinci/Journey instances to have separate cookies, sessions, and token storage [SDKS-4588]

## [1.3.1]
#### Fixed
- Fixed an issue in the `PingProtect` module causing a crash on iOS 17+ due to an incorrect actor executor assumption [SDKS-4494] 
- Updated all targets to use the Swift 6 compiler [SDKS-4499]

## [1.3.0]
#### Added
- New `PingProtect` module [SDKS-4071]
- Support for the `Protect` collector and integration with DaVinci [SDKS-4073]
- New `PingOidc` login module with integrated browser support [SDKS-4149]

#### Updated
- Country code format for the `PhoneNumber` collector in DaVinci [SDKS-4199]
- Redesigned and improved PingExample app [SDKS-4104]

## [1.2.0]

#### Added
- Support for native social login with Apple, Google and Facebook [SDKS-3450]
- Support for PingOne Forms MFA OTP components `DEVICE_REGISTRATION`, `DEVICE_AUTHENTICATION`, and `PHONE_NUMBER` [SDKS-3563]
- Support for accessing the previous `ContinueNode` from `ErrorNode` [SDKS-3891]
- Support for accessing the `key` attribute of `LabelCollector` [SDKS-3956]
- New `PingExternalIdPApple` module [SDKS-3958]
- New `PingExternalIdPGoogle` module [SDKS-3958]
- New `PingExternalIdPFacebook` module [SDKS-3958]

#### Fixed
- Resolved an issue where cookies were incorrectly cleared from in-memory storage on requests containing a `Set-Cookie` header [SDKS-4189]

#### Changed
- Renamed `PingExternal-idp` module to `PingExternalIdP` [SDKS-3958]

## [1.1.0]

#### Added
- Support for PingOne Forms field types LABEL, CHECKBOX, DROPDOWN, COMBOBOX, RADIO, PASSWORD, PASSWORD_VERIFY, FLOWLINK [SDKS-3671, SDKS-3672]
- Support for validation of PingOne Forms fields [SDKS-3671, SDKS-3672]
- Handling default values for PingOne Forms fields [SDKS-3674]
- Interface for access of ErrorNode with validation error [SDKS-3675]
- Support for Social Login with Browser Redirect [SDKS-3720]
- Support for `Accept-Language` header [SDKS-3623]
- Swift 6 Support [SDKS-3728]
- New `PingBrowser` module [SDKS-3920]
- New `PingExternal-idp` module [SDKS-3920]

## [1.0.0]
- General Availability release of the Ping SDK for iOS

#### Added
- Added Logger initial version
- Added Storage initial version
- Added Oidc initial version
- Added Orchestrate initial version
- Added Davinci initial version
