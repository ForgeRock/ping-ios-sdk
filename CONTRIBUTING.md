# Contributing to the Ping Orchestration SDK for iOS 

Thank you for considering contributing to the Ping Orchestration SDK for iOS! We appreciate your time and effort.

This document outlines the guidelines for contributing to this project. Please read it before getting started.

## 1. Setting Up Your Development Environment

### Prerequisites

- A GitHub account with Git installed locally.
- The latest stable version of [Xcode](https://developer.apple.com/xcode/).
- iOS 16.0 or higher.
- A PingOne and Ping AIC tenants or PingAM instance

### Fork and Clone the Repository

1. **Fork the repository** on GitHub.
2. **Clone your fork** locally:
    ```sh
    git clone https://github.com/YOUR_USERNAME/ping-ios-sdk.git
    cd ping-ios-sdk
    ```
3. **Open the project** in Xcode using the sample app workspace:
    ```sh
    open SampleApps/Ping.xcworkspace
    ```
4. **Verify the build** before making any changes:
    ```sh
    swift build
    ```

## 2. Project Structure

This is the Ping Orchestration SDK for iOS, a modular Swift Package Manager-based SDK that integrates with the PingAM, Ping AIC, and PingOne platforms. The SDK is organized into multiple target modules:

### Core Modules
- **PingBrowser**: Browser-based authentication flows
- **PingCommons**: Shared utilities
- **PingDavinciPlugin**: Lightweight protocol layer decoupling modules from PingDavinci
- **PingDeviceId**: Device identification utilities
- **PingDeviceProfile**: Modular device signal collection
- **PingExternalIdP**: Base external identity provider framework
- **PingJourneyPlugin**: Lightweight protocol layer decoupling modules from PingJourney
- **PingLogger**: Logging utilities (foundation module)
- **PingNetwork**: Protocol-based HTTP client with async/await
- **PingOidc**: OpenID Connect implementation
- **PingOrchestrate**: Core orchestration framework that manages workflows and modules
- **PingStorage**: Storage abstractions including Keychain, Memory, and encrypted storage

### Specialized Modules
- **PingAuthMigration**: Migrate credentials from the legacy FRAuthenticator SDK
- **PingBinding**: Device binding and signing with Secure Enclave
- **PingDavinci**: DaVinci flow handling and collector implementations
- **PingDeviceClient**: Device management REST API client for PingAM/Ping AIC
- **PingExternalIdPApple**: Apple Sign-In integration
- **PingExternalIdPGoogle**: Google Sign-In integration  
- **PingExternalIdPFacebook**: Facebook Login integration
- **PingFido**: FIDO2/WebAuthn (Passkeys) authentication
- **PingOath**: TOTP/HOTP MFA credential management
- **PingProtect**: Device protection and risk assessment
- **PingPush**: Push notification MFA
- **PingJourney**: Authentication journey management

### Module Dependencies
A number of the modules have a dependency hierarchy, as follows:
- `PingOrchestrate` depends on `PingLogger` and `PingStorage`
- `PingOidc` depends on `PingOrchestrate`
- `PingDavinci` depends on `PingOidc`
- External IdP modules depend on `PingExternalIdP`, which depends on `PingDavinci` and `PingBrowser`
- `PingProtect` depends on `PingDavinci` and external PingOneSignals SDK

For a full description of each module, see the [Modules](./README.md#modules) section in the README.

## 3. Building and Testing

Before submitting any changes, ensure the project builds and all tests pass.

### Build with Swift Package Manager

```sh
swift build
```

### Run all unit tests

```sh
xcodebuild test \
  -workspace SampleApps/Ping.xcworkspace \
  -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -enableCodeCoverage YES
```

### Run tests for a specific module

You can target individual test suites to speed up your feedback loop. Replace `<ModuleTests>` with the test target name (e.g. `DavinciTests`, `OidcTests`, `OathTests`).

```sh
xcodebuild test \
  -workspace SampleApps/Ping.xcworkspace \
  -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -only-testing:<ModuleTests>
```

Some common examples:

```sh
# Core orchestration and OIDC
xcodebuild test -workspace SampleApps/Ping.xcworkspace -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -only-testing:OrchestrateTests

# DaVinci
xcodebuild test -workspace SampleApps/Ping.xcworkspace -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -only-testing:DavinciTests

# MFA
xcodebuild test -workspace SampleApps/Ping.xcworkspace -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -only-testing:OathTests

xcodebuild test -workspace SampleApps/Ping.xcworkspace -scheme PingTestHost \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.3.1' \
  -only-testing:PushTests
```

Ensure that all existing tests pass and that you add new tests for any new functionality you introduce.

### Check the coverage of the lines you changed

Whole-project coverage moves slowly and can hide untested changes. `./diff-coverage.sh` checks coverage of **only the production Swift lines you changed** using [diff-cover](https://github.com/Bachmann1234/diff_cover), with an 80% threshold. Sample apps, the test host, and test sources are excluded.

Install Python 3.10+, `diff-cover[toml]` 10.6.0, and [xcresultparser 1.9.3](https://github.com/a7ex/xcresultparser/releases/tag/1.9.3) (the same converter installed in `.github/workflows/build-and-test.yaml`). The `toml` extra is required on Python 3.10, which has no standard-library `tomllib`:

```sh
pipx install 'diff-cover[toml]==10.6.0'

./diff-coverage.sh                     # run PingTestHost with coverage, then check
./diff-coverage.sh --no-tests          # reuse TestResults.xcresult
./diff-coverage.sh --base origin/develop
./diff-coverage.sh --committed-only    # ignore uncommitted changes
```

The script prints uncovered file and line numbers and writes HTML, Markdown, JSON, and Cobertura reports to `build/diff-coverage/`. It combines committed and uncommitted edits into one diff, so local line numbers match the tested working tree. `--no-tests` assumes the existing result bundle matches the current source.

Coverage includes the existing `PingTestHost` unit and simulator integration tests; BrowserStack tests do not contribute. In CI, the separate **Diff coverage** job uses the same reports and threshold. Below-threshold results are informational until the repository variable `DIFF_COVERAGE_ENFORCE=true`; setup and report-generation errors always fail. Making the check merge-blocking also requires adding it to the branch ruleset's required status checks.

A credentialless fork run cannot measure changes to `Recognize`; those changes require authorized maintainer verification with `/run-ci`. Its PR comment does not replace the native required check, so do not require diff coverage for those PRs until a supported required-status mechanism is configured.

## 4. Build API Reference Documentation

The project uses [Jazzy](https://github.com/realm/jazzy) to generate HTML API reference documentation. A convenience script is included at the root of the repository.

### Install Jazzy

```sh
[sudo] gem install jazzy
```

### Generate documentation for all modules

```sh
./generate-docs.sh
```

The generated HTML output will be placed in `docs/`.

## 5. Regenerate the Device Model Catalog

`DeviceProfile` ships a static catalog mapping Apple hardware model identifiers
(e.g. `iPhone15,2`) to their commercial names (e.g. `iPhone 14 Pro`), used by
`DeviceModelResolver`. When Apple releases new hardware, regenerate it with the
maintenance script at the root of the repository:

```sh
./generate-device-model-catalog.sh
```

The script's curated `KNOWN_NAMES` table is the source of truth: every entry in
it is written to
`DeviceProfile/DeviceProfile/Collectors/DeviceModelCatalog.swift` as a sorted
Swift dictionary literal. The current public identifier references are fetched
only to report hardware that still needs a name (and curated entries that no
source lists yet, which are still emitted). It requires network access and
`python3`, and is run by hand only — it is not part of the build or CI.
Identifiers without a verified commercial name are reported and skipped; add
them to `KNOWN_NAMES` (checking the names against Apple's "Identify your
iPhone/iPad model" support articles) and rerun. Identifiers of devices that
cannot run the SDK's minimum iOS version (see `Package.swift`) are excluded
from `KNOWN_NAMES` as unreachable. Review the diff before
committing.

## 6. Standards of Practice

This project follows the internal standards maintained by the Ping Identity SDK team. Please review and adhere to these guidelines before submitting any code:

- [iOS Style Guide](https://github.com/ForgeRock/sdk-standards-of-practice/blob/main/code-style/ios-styleguide.md)
- [iOS Security Guidelines](https://github.com/ForgeRock/sdk-standards-of-practice/blob/main/security/security-guidelines-ios.md)

In general, try to match the style of the existing code in the project.

## 7. Submitting a Pull Request

### 1. Create a new branch

Always branch off from `develop`. Avoid committing directly to `develop` or `main`.

```sh
git checkout -b feature/my-new-feature
```

### 2. Make and commit your changes

Write clean, readable code. Add tests for new functionality and update documentation where relevant.

Commits must be **signed**. See the [GitHub docs](https://docs.github.com/en/authentication/managing-commit-signature-verification/signing-commits) for setup instructions.

Use the following commit message format:

```
[TYPE] Short description of the changes
```

| Type | When to use |
|------|-------------|
| `feat` | A new feature |
| `fix` | A bug fix |
| `docs` | Documentation changes only |
| `refactor` | Code restructuring with no behaviour change |
| `test` | Adding or modifying tests |

Example:

```sh
git commit -S -m "feat: add TOTP token refresh support"
```

### 3. Push and open a Pull Request

```sh
git push origin feature/my-new-feature
```

Open a Pull Request targeting the `develop` branch of the original repository. Fill out the PR template, which includes:

- A clear description of **what** was changed and **why**.
- A link to the related JIRA ticket, if applicable.
- Any relevant context, screenshots, or notes about breaking changes.

Your PR will be reviewed by the project maintainers. Be prepared to address feedback and keep your branch up to date with `develop`.

## License

By contributing to the Ping Orchestration SDK for iOS, you agree that your contributions will be licensed under the [MIT License](LICENSE) that covers the project.

&copy; Copyright 2025-2026 Ping Identity Corporation. All Rights Reserved.
