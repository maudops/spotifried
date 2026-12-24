import Foundation

// The address Spotify's image view last loaded from: a Foundation.URL in an ivar, which only Swift can read. `room` is the
// ivar's own size; anything else there is left alone.
@_cdecl("SGRLucidURLAt")
public func SGRLucidURLAt(_ place: UnsafeRawPointer, _ room: Int) -> NSString? {
    guard MemoryLayout<URL?>.size <= room else { return nil }
    return place.assumingMemoryBound(to: URL?.self).pointee?.absoluteString as NSString?
}
