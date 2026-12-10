import Foundation
import Security

/// Verifies a Mach-O executable's Apple code signature against a designated
/// requirement before Silo Node executes it.
struct CodeSignatureVerifier: Sendable {
    /// Silo Media L.L.C.'s Apple Developer Team ID.
    static let siloTeamID = "298TA5KFL8"
    /// The code signature identifier the server's release build gives
    /// `silo-darwin-arm64` (distinct from the Mac App Store client
    /// `org.siloserver.silo` and this menu bar app's `org.siloserver.node`).
    static let siloNodeIdentifier = "org.siloserver.node.agent"

    /// Requires an Apple Developer ID Application signature
    /// (`1.2.840.113635.100.6.1.13`), Developer ID CA (`1.2.840.113635.100.6.2.6`),
    /// Silo's Team ID, and the node binary's own identifier.
    static let siloNodeRequirement =
        #"anchor apple generic and identifier "\#(siloNodeIdentifier)" "#
        + #"and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ "#
        + #"and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ "#
        + #"and certificate leaf[subject.OU] = "\#(siloTeamID)""#

    let requirement: String
    let requireHardenedRuntime: Bool

    init(requirement: String = Self.siloNodeRequirement, requireHardenedRuntime: Bool = true) {
        self.requirement = requirement
        self.requireHardenedRuntime = requireHardenedRuntime
    }

    enum Failure: LocalizedError, Equatable {
        case unreadable(OSStatus)
        case invalidRequirement(OSStatus)
        case untrusted(OSStatus)
        case missingHardenedRuntime

        var errorDescription: String? {
            switch self {
            case .unreadable:
                "The downloaded node could not be inspected for a code signature. Nothing was installed."
            case .invalidRequirement:
                "The code signature check could not be configured. Nothing was installed."
            case .untrusted:
                "The downloaded node isn't signed with Silo's Developer ID. Nothing was installed. Update your Silo server to an official signed release, or pair from Terminal if you built the server from source."
            case .missingHardenedRuntime:
                "The downloaded node isn't signed with hardened runtime enabled. Nothing was installed."
            }
        }
    }

    /// Validates `binary` strictly against `requirement` and, by default,
    /// requires hardened runtime (`SecCodeSignatureFlags.runtime`).
    func verify(binary: URL) throws {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(binary as CFURL, [], &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            throw Failure.unreadable(createStatus)
        }

        var secRequirement: SecRequirement?
        let requirementStatus = SecRequirementCreateWithString(requirement as CFString, [], &secRequirement)
        guard requirementStatus == errSecSuccess, let secRequirement else {
            throw Failure.invalidRequirement(requirementStatus)
        }

        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        let checkStatus = SecStaticCodeCheckValidityWithErrors(staticCode, flags, secRequirement, nil)
        guard checkStatus == errSecSuccess else {
            throw Failure.untrusted(checkStatus)
        }

        if requireHardenedRuntime {
            var infoRef: CFDictionary?
            let infoStatus = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef)
            guard infoStatus == errSecSuccess,
                  let info = infoRef as? [String: Any],
                  let codeFlags = info[kSecCodeInfoFlags as String] as? UInt32,
                  (codeFlags & SecCodeSignatureFlags.runtime.rawValue) != 0 else {
                throw Failure.missingHardenedRuntime
            }
        }
    }
}
