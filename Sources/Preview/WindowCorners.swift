import AppKit
import Columns

// Resolve these optional queries independently from the mandatory Space APIs.
@MainActor
enum WindowCorners {
    typealias Query = @convention(c) (Int32, CFArray, UInt) -> Unmanaged<CFTypeRef>?
    typealias Rows = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    typealias Next = @convention(c) (CFTypeRef) -> Bool
    typealias Read = @convention(c) (CFTypeRef, Int) -> Unmanaged<CFArray>?

    // RTLD_DEFAULT searches the frameworks already loaded by main.swift.
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    private static let query = symbol("SLSWindowQueryWindows", Query.self)
    private static let rows = symbol("SLSWindowQueryResultCopyWindows", Rows.self)
    private static let next = symbol("SLSWindowIteratorAdvance", Next.self)
    private static let readers = ["SLSWindowIteratorGetResolvedCornerRadii", "SLSWindowIteratorGetCornerRadii"]
        .compactMap { symbol($0, Read.self) }

    static func read(_ id: UInt32) -> OutlineCorners? {
        guard let result = query?(cid, [NSNumber(value: id)] as CFArray, 0)?.takeRetainedValue(),
              let cursor = rows?(result)?.takeRetainedValue(), next?(cursor) == true else { return nil }
        for read in readers {
            guard let numbers = read(cursor, 0)?.takeRetainedValue() as? [NSNumber],
                  let corners = OutlineCorners(numbers.map { CGFloat($0.doubleValue) }) else { continue }
            return corners
        }
        return nil
    }
}
