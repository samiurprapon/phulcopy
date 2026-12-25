/*
 PasteboardRoundTripTests.swift
 PhulcopyTests

 What `PasteboardWriter` writes, `PasteboardReader` must read back as the same kind.
*/

import AppKit
import XCTest

@testable import Phulcopy

@MainActor
final class PasteboardRoundTripTests: XCTestCase {
  /// Private, so tests never touch the user's clipboard.
  private func withPasteboard(_ body: (NSPasteboard, PasteboardWriter) throws -> Void) rethrows {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try body(pasteboard, PasteboardWriter(pasteboard: pasteboard))
  }

  func testText() {
    withPasteboard { pasteboard, writer in
      let count = writer.writeText("hello")
      XCTAssertEqual(count, pasteboard.changeCount)
      guard case .text("hello") = PasteboardReader.read(from: pasteboard) else {
        return XCTFail("expected text")
      }
    }
  }

  func testConcealedTextIsPastableButNeverCaptured() {
    withPasteboard { pasteboard, writer in
      let count = writer.writeConcealedText("123456")
      XCTAssertEqual(count, pasteboard.changeCount)
      XCTAssertEqual(pasteboard.string(forType: .string), "123456")
      XCTAssertNil(PasteboardReader.read(from: pasteboard))
    }
  }

  func testFilesWinOverTheirPathText() {
    withPasteboard { pasteboard, writer in
      let paths = ["/tmp/a b.txt", "/tmp/c.txt"]
      let count = writer.writeFiles(paths: paths)
      XCTAssertEqual(count, pasteboard.changeCount)
      XCTAssertEqual(pasteboard.string(forType: .string), "/tmp/a b.txt\n/tmp/c.txt")
      guard case .files(let read) = PasteboardReader.read(from: pasteboard) else {
        return XCTFail("expected files")
      }
      XCTAssertEqual(read, paths)
    }
  }

  func testImageKeepsItsBytesAndOffersTheOtherFormat() throws {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))

    withPasteboard { pasteboard, writer in
      let count = writer.writeImage(png)
      XCTAssertEqual(count, pasteboard.changeCount)
      guard case .image(let image) = PasteboardReader.read(from: pasteboard) else {
        return XCTFail("expected image")
      }
      XCTAssertEqual(image.data, png)
      XCTAssertEqual(image.width, 30)
      XCTAssertEqual(image.height, 20)
      XCTAssertNotNil(pasteboard.data(forType: .tiff))
    }
  }

  func testEmptyPasteboardReadsAsNothing() {
    withPasteboard { pasteboard, _ in
      pasteboard.clearContents()
      XCTAssertNil(PasteboardReader.read(from: pasteboard))
    }
  }

  func testEmptyOrCorruptImageDataIsIgnored() {
    withPasteboard { pasteboard, _ in
      pasteboard.clearContents()
      pasteboard.setData(Data(), forType: .png)
      XCTAssertNil(PasteboardReader.read(from: pasteboard))

      pasteboard.clearContents()
      pasteboard.setData(Data("not a real png".utf8), forType: .png)
      XCTAssertNil(PasteboardReader.read(from: pasteboard))
    }
  }

  func testImageFlavorProviderIsReleasedWhenPasteboardIsReplaced() throws {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 20, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))

    withPasteboard { pasteboard, writer in
      _ = writer.writeImage(png)
      XCTAssertTrue(writer.hasImageProvider)
      XCTAssertNotNil(pasteboard.data(forType: .tiff))

      _ = writer.writeText("replaced")
      XCTAssertFalse(writer.hasImageProvider)

      _ = writer.writeImage(png)
      XCTAssertTrue(writer.hasImageProvider)

      // External overwrite should trigger `pasteboardFinishedWithDataProvider`.
      pasteboard.clearContents()
      pasteboard.setString("external", forType: .string)
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      XCTAssertFalse(writer.hasImageProvider)
    }
  }
}
