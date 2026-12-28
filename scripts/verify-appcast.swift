// Verify against the public key in Bio, without needing access to the signing Mac.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Appcast verification failed: \(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 4 else { fail("expected Bio.app, appcast.xml, and the ZIP") }
let app = URL(fileURLWithPath: CommandLine.arguments[1])
let feed = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
let archive = URL(fileURLWithPath: CommandLine.arguments[3])
let info = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
guard let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
      let encoded = plist["SUPublicEDKey"] as? String, let keyData = Data(base64Encoded: encoded),
      let version = plist["CFBundleShortVersionString"] as? String,
      let build = plist["CFBundleVersion"] as? String,
      plist["CFBundleIdentifier"] as? String == "com.bio.monitor",
      plist["SUFeedURL"] as? String == "https://github.com/xnmeet/Bio/releases/latest/download/appcast.xml",
      plist["SURequireSignedFeed"] as? Bool == true,
      plist["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
      plist["SURequireFeedBundleIdentifier"] as? Bool == true,
      plist["SUEnableAutomaticChecks"] as? Bool == true,
      plist["SUScheduledCheckInterval"] as? Int == 86400,
      plist["SUAutomaticallyUpdate"] as? Bool == false,
      plist["SUAllowsAutomaticUpdates"] as? Bool == false else { fail("unexpected updater configuration") }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)

// Sparkle signs the exact bytes preceding the final signature comment.
guard let marker = feed.range(of: Data("<!-- sparkle-signatures:\n".utf8), options: .backwards),
      let trailer = String(data: feed[marker.upperBound...], encoding: .utf8),
      trailer.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("-->") else {
    fail("missing feed signature")
}
let content = feed[..<marker.lowerBound]
func field(_ name: String) -> String? {
    trailer.split(separator: "\n").first { $0.hasPrefix(name + ":") }
        .map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) }
}
guard let signature = Data(base64Encoded: field("edSignature") ?? ""),
      field("length") == String(content.count),
      key.isValidSignature(signature, for: content) else { fail("invalid feed signature") }

let xml = try XMLDocument(data: content, options: .nodeLoadExternalEntitiesNever)
func value(_ xpath: String) throws -> String? {
    let matches = try xml.nodes(forXPath: xpath)
    return matches.count == 1 ? matches[0].stringValue : nil
}
let item = "/rss/channel/item"
let expectedURL = "https://github.com/xnmeet/Bio/releases/download/v\(version)/\(archive.lastPathComponent)"
guard try value("/rss/channel/*[local-name()='bundleIdentifier']") == "com.bio.monitor",
      try value(item + "/*[local-name()='version']") == build,
      try value(item + "/*[local-name()='shortVersionString']") == version,
      try value(item + "/enclosure/@url") == expectedURL else { fail("incorrect bundle, version or download URL") }
let zip = try Data(contentsOf: archive, options: .mappedIfSafe)
guard try value(item + "/enclosure/@length") == String(zip.count),
      let zipSignature = try value(item + "/enclosure/@*[local-name()='edSignature']"),
      let signatureBytes = Data(base64Encoded: zipSignature),
      key.isValidSignature(signatureBytes, for: zip) else { fail("invalid ZIP length or signature") }
print("Verified signed feed and ZIP for Bio \(version) (\(build)).")
