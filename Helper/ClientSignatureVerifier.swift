import Foundation
import LumiCoreFoundation
import Security

/// 校验连接到特权助手的 XPC 客户端身份，防止任意第三方进程越权调用。
enum ClientSignatureVerifier {
    static func isAuthorizedClient(pid: pid_t) -> Bool {
        var clientCode: SecCode?
        let attributes = [kSecGuestAttributePid: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &clientCode) == errSecSuccess,
              let clientCode
        else {
            return false
        }

        // 1. Validate client code signature integrity.
        guard SecCodeCheckValidity(clientCode, [], nil) == errSecSuccess else {
            return false
        }

        // 2. Inspect signing info (Bundle ID + Team ID).
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(clientCode, [], &staticCode) == errSecSuccess,
              let staticCode
        else {
            return false
        }

        guard let clientInfo = signingInfo(for: staticCode) else {
            return false
        }

        let clientIdentifier = clientInfo[kSecCodeInfoIdentifier as String] as? String
        guard clientIdentifier == LumiCoreFoundationInfo.appBundleIdentifier else {
            return false
        }

        // 3. When helper itself is signed with an Apple Developer Team ID, require exact Team ID match.
        if let helperTeamID = currentProcessTeamID() {
            let clientTeamID = clientInfo[kSecCodeInfoTeamIdentifier as String] as? String
            guard clientTeamID == helperTeamID else {
                return false
            }
        }

        return true
    }

    private static func signingInfo(for staticCode: SecStaticCode) -> [String: Any]? {
        var infoRef: CFDictionary?
        let status = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &infoRef
        )
        guard status == errSecSuccess else { return nil }
        return infoRef as? [String: Any]
    }

    private static func currentProcessTeamID() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return nil
        }
        return signingInfo(for: staticCode)?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
