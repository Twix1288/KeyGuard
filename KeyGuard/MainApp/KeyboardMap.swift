import Foundation

struct KeyboardCoordinate {
    let x: Double
    let y: Double
}

class KeyboardMap {
    static let shared = KeyboardMap()
    
    // Maps macOS virtual keycodes to (X, Y) physical layout coordinates
    // Based on US QWERTY standard Apple Magic Keyboard.
    // Center-to-center distance normalized to 1.0
    private let coordinates: [Int: KeyboardCoordinate] = [
        // Row 1 (Numbers)
        50: KeyboardCoordinate(x: 0.0, y: 0.0), // `
        18: KeyboardCoordinate(x: 1.0, y: 0.0), // 1
        19: KeyboardCoordinate(x: 2.0, y: 0.0), // 2
        20: KeyboardCoordinate(x: 3.0, y: 0.0), // 3
        21: KeyboardCoordinate(x: 4.0, y: 0.0), // 4
        23: KeyboardCoordinate(x: 5.0, y: 0.0), // 5
        22: KeyboardCoordinate(x: 6.0, y: 0.0), // 6
        26: KeyboardCoordinate(x: 7.0, y: 0.0), // 7
        28: KeyboardCoordinate(x: 8.0, y: 0.0), // 8
        25: KeyboardCoordinate(x: 9.0, y: 0.0), // 9
        29: KeyboardCoordinate(x: 10.0, y: 0.0), // 0
        27: KeyboardCoordinate(x: 11.0, y: 0.0), // -
        24: KeyboardCoordinate(x: 12.0, y: 0.0), // =
        51: KeyboardCoordinate(x: 13.5, y: 0.0), // Delete
        
        // Row 2 (QWERTY)
        48: KeyboardCoordinate(x: 0.5, y: 1.0), // Tab
        12: KeyboardCoordinate(x: 1.5, y: 1.0), // q
        13: KeyboardCoordinate(x: 2.5, y: 1.0), // w
        14: KeyboardCoordinate(x: 3.5, y: 1.0), // e
        15: KeyboardCoordinate(x: 4.5, y: 1.0), // r
        17: KeyboardCoordinate(x: 5.5, y: 1.0), // t
        16: KeyboardCoordinate(x: 6.5, y: 1.0), // y
        32: KeyboardCoordinate(x: 7.5, y: 1.0), // u
        34: KeyboardCoordinate(x: 8.5, y: 1.0), // i
        31: KeyboardCoordinate(x: 9.5, y: 1.0), // o
        35: KeyboardCoordinate(x: 10.5, y: 1.0), // p
        33: KeyboardCoordinate(x: 11.5, y: 1.0), // [
        30: KeyboardCoordinate(x: 12.5, y: 1.0), // ]
        42: KeyboardCoordinate(x: 13.5, y: 1.0), // \
        
        // Row 3 (ASDF)
        57: KeyboardCoordinate(x: 0.75, y: 2.0), // Caps
        0: KeyboardCoordinate(x: 1.75, y: 2.0), // a
        1: KeyboardCoordinate(x: 2.75, y: 2.0), // s
        2: KeyboardCoordinate(x: 3.75, y: 2.0), // d
        3: KeyboardCoordinate(x: 4.75, y: 2.0), // f
        5: KeyboardCoordinate(x: 5.75, y: 2.0), // g
        4: KeyboardCoordinate(x: 6.75, y: 2.0), // h
        38: KeyboardCoordinate(x: 7.75, y: 2.0), // j
        40: KeyboardCoordinate(x: 8.75, y: 2.0), // k
        37: KeyboardCoordinate(x: 9.75, y: 2.0), // l
        41: KeyboardCoordinate(x: 10.75, y: 2.0), // ;
        39: KeyboardCoordinate(x: 11.75, y: 2.0), // '
        36: KeyboardCoordinate(x: 13.0, y: 2.0), // Return
        
        // Row 4 (ZXCV)
        56: KeyboardCoordinate(x: 1.25, y: 3.0), // LShift
        6: KeyboardCoordinate(x: 2.25, y: 3.0), // z
        7: KeyboardCoordinate(x: 3.25, y: 3.0), // x
        8: KeyboardCoordinate(x: 4.25, y: 3.0), // c
        9: KeyboardCoordinate(x: 5.25, y: 3.0), // v
        11: KeyboardCoordinate(x: 6.25, y: 3.0), // b
        45: KeyboardCoordinate(x: 7.25, y: 3.0), // n
        46: KeyboardCoordinate(x: 8.25, y: 3.0), // m
        43: KeyboardCoordinate(x: 9.25, y: 3.0), // ,
        47: KeyboardCoordinate(x: 10.25, y: 3.0), // .
        44: KeyboardCoordinate(x: 11.25, y: 3.0), // /
        60: KeyboardCoordinate(x: 13.0, y: 3.0), // RShift
        
        // Row 5 (Modifiers & Space)
        49: KeyboardCoordinate(x: 6.0, y: 4.0) // Space (Center approx)
    ]
    
    func getDistance(key1: Int, key2: Int) -> Double {
        guard let p1 = coordinates[key1], let p2 = coordinates[key2] else {
            // Default penalty distance for unknown/unmapped keys
            return 5.0
        }
        let dx = p1.x - p2.x
        let dy = p1.y - p2.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
