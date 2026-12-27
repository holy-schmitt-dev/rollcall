import CryptoKit
import Foundation

extension NetworkID {
    /// The name of this network's files on disk: a digest, so the network's own name is not in a file name.
    var fileStem: String {
        SHA256.hash(data: Data(value.utf8)).prefix(8).map { byte in
            String(byte, radix: 16).count == 1 ? "0" + String(byte, radix: 16) : String(byte, radix: 16)
        }.joined()
    }
}
