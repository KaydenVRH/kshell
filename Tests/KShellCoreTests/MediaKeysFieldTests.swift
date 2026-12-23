import AppKit
import XCTest
@testable import KShellCore

final class MediaKeysFieldTests: XCTestCase {
    private func event(subtype: Int16, data: Int) throws -> CGEvent {
        let made = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: 0, context: nil, subtype: subtype, data1: data, data2: -1)
        return try XCTUnwrap(made?.cgEvent)
    }

    /// The special keys' data is read off the event itself, as NSEvent has it.
    func testReadsASpecialKeysData() throws {
        for key in [0, 1, 4, 7] { // volume up and down, Caps Lock, mute
            for state in [0xA, 0xB] {
                let data = key << 16 | state << 8
                XCTAssertEqual(MediaKeys.auxData(try event(subtype: 8, data: data)), data)
            }
        }
        XCTAssertNil(MediaKeys.auxData(try event(subtype: 7, data: 0)), "some other system event")
    }
}
