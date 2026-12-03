import CryptoKit
import Foundation

enum ToolError: LocalizedError {
    case usage(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .usage(let text), .invalid(let text): return text
        }
    }
}

func base64(_ data: Data) -> String {
    data.base64EncodedString()
}

func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func generateKey(outputDirectory: URL) throws {
    try FileManager.default.createDirectory(
        at: outputDirectory, withIntermediateDirectories: true)
    let key = Curve25519.Signing.PrivateKey()
    let privateURL = outputDirectory.appendingPathComponent("device-pack-private-key.txt")
    let publicURL = outputDirectory.appendingPathComponent("device-pack-public-key.txt")
    try Data(base64(key.rawRepresentation).utf8).write(to: privateURL, options: .atomic)
    try Data(base64(key.publicKey.rawRepresentation).utf8)
        .write(to: publicURL, options: .atomic)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o600], ofItemAtPath: privateURL.path)
    print("Private key:", privateURL.path)
    print("Public key:", publicURL.path)
    print("Public key value:", base64(key.publicKey.rawRepresentation))
}

func sign(privateKeyURL: URL, packURL: URL, publicPackURL: String,
          outputURL: URL) throws {
    let keyText = try String(contentsOf: privateKeyURL, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let rawKey = Data(base64Encoded: keyText) else {
        throw ToolError.invalid("私钥不是有效的 Base64")
    }
    let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: rawKey)
    let packData = try Data(contentsOf: packURL)
    guard packData.count <= 2 * 1024 * 1024 else {
        throw ToolError.invalid("协议包超过 2 MiB")
    }
    let object = try JSONSerialization.jsonObject(with: packData)
    guard let json = object as? [String: Any],
          let version = json["version"] as? Int,
          let generatedFrom = json["generatedFrom"] as? String,
          version > 0 else {
        throw ToolError.invalid("协议包缺少 version 或 generatedFrom")
    }
    guard let url = URL(string: publicPackURL), url.scheme == "https" else {
        throw ToolError.invalid("公开协议包地址必须使用 HTTPS")
    }

    let signature = try privateKey.signature(for: packData)
    let manifest: [String: Any] = [
        "schema": 1,
        "version": version,
        "generatedFrom": generatedFrom,
        "packURL": publicPackURL,
        "sha256": sha256(packData),
        "signature": base64(signature),
    ]
    let output = try JSONSerialization.data(
        withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    try output.write(to: outputURL, options: .atomic)
    print("Manifest:", outputURL.path)
    print("SHA256:", sha256(packData))
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    guard let command = arguments.first else {
        throw ToolError.usage(
            "Usage: device-pack-tool.swift generate-key <directory> | "
            + "sign <private-key> <pack.json> <https-pack-url> <manifest.json>")
    }
    switch command {
    case "generate-key":
        guard arguments.count == 2 else {
            throw ToolError.usage("Usage: generate-key <directory>")
        }
        try generateKey(outputDirectory: URL(fileURLWithPath: arguments[1]))
    case "sign":
        guard arguments.count == 5 else {
            throw ToolError.usage(
                "Usage: sign <private-key> <pack.json> <https-pack-url> <manifest.json>")
        }
        try sign(
            privateKeyURL: URL(fileURLWithPath: arguments[1]),
            packURL: URL(fileURLWithPath: arguments[2]),
            publicPackURL: arguments[3],
            outputURL: URL(fileURLWithPath: arguments[4]))
    default:
        throw ToolError.usage("Unknown command: \(command)")
    }
} catch {
    fputs("error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
