// Fast regression without the UI/controller host. The external writer uses
// different extents and compression for the combined and editable user mask.
import Foundation

@main enum PSDPlaneChecks {
    static func main() throws {
        let url = URL(fileURLWithPath:"PSDImportTests/Fixtures/vectorDual.psd")
        let data = try Data(contentsOf:url)
        let layers = try PSDParser.parse(data)
        guard layers.count == 2, let user = layers[0].mask,
              let separate = layers[0].vectorMask, let proxy = layers[1].vectorMask else {
            fatalError("missing editable PSD mask")
        }
        precondition(user.left == 18 && user.top == 23 && user.width == 40 && user.height == 28)
        precondition(user.samples.count == 1120 && !user.disabled && user.outside == 0)
        for y in 0..<28 {
            for x in 0..<40 {
                let intended = UInt8(truncatingIfNeeded:x*17 + y*7)
                precondition(user.samples[40*y + x] == intended)
            }
        }
        precondition(separate.contours.count == 1 && separate.density == 255)
        precondition(layers[1].mask == nil && proxy.density == 117 && !proxy.disabled)
        // Truncated and substituted vector blocks must not be flattened
        // silently into the precomposited proxy.
        for signature in ["8BIMvmsk","8BIMvsms"] {
            guard let position = data.range(of:Data(signature.utf8))?.upperBound else {
                fatalError("missing PSD vector tag")
            }
            for length:UInt32 in [0,1,7,8,9,21,32,35,60,99,UInt32.max] {
                var altered = data
                altered.replaceSubrange(position..<(position+4),with:[24,16,8,0].map { UInt8(truncatingIfNeeded:length >> $0) })
                precondition((try? PSDParser.parse(altered)) == nil)
            }
        }
        print("PASS L19 PLANES: 1120 uncombined -3 samples, independent -2 proxy excluded, density 117, 22 malformed blocks rejected.")
    }
}
