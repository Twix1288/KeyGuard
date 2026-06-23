import Foundation
import CoreGraphics
var info = [CGEventTapInformation]()
var count: UInt32 = 0
CGGetEventTapList(0, nil, &count)
