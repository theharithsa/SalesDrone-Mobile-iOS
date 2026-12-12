import CoreImage
import SwiftUI
import XCTest
@testable import SalesDrone

@MainActor
final class AccountAvatarTests: XCTestCase {
    func testPhotoRendersAndIsReplacedByTheNextAccountsInitials() async throws {
        let size = CGSize(width: 46, height: 46)
        let bounds = CGRect(origin: .zero, size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
        let png = renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(bounds)
        }
        let photo = try XCTUnwrap(URL(string: "data:image/png;base64," + png.base64EncodedString()))
        let broken = try XCTUnwrap(URL(string: "data:image/png;base64,bm90YW5pbWFnZQ=="))
        let fallback = AccountAvatarImage(name: "Jordan Lee", photoURL: nil, size: size.width)
        let host = UIHostingController(rootView: fallback)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let container = UIViewController()
        window.rootViewController = container
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }
        container.addChild(host)
        container.view.addSubview(host.view)
        host.view.frame = CGRect(origin: CGPoint(x: 30, y: 120), size: size)
        host.didMove(toParent: container)

        func snapshot() -> UIImage {
            host.view.layoutIfNeeded()
            return renderer.image { _ in
                host.view.drawHierarchy(in: bounds, afterScreenUpdates: true)
            }
        }
        let initials = try XCTUnwrap(snapshot().pngData())
        let context = CIContext()
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        host.rootView = AccountAvatarImage(name: "Morgan Park", photoURL: photo, size: size.width)
        let displayedPhoto = await waitForDrawing {
            guard let image = CIImage(image: snapshot()) else { return false }
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 23, y: 23, width: 1, height: 1),
                           format: .RGBA8, colorSpace: colorSpace)
            return pixel[0] > 220 && pixel[1] < 30 && pixel[2] < 30
        }
        XCTAssertTrue(displayedPhoto, "The Google photo path should draw the supplied portrait.")

        host.rootView = AccountAvatarImage(name: "Jordan Lee", photoURL: broken, size: size.width)
        let displayedInitials = await waitForDrawing { snapshot().pngData() == initials }
        XCTAssertTrue(displayedInitials, "A missing or unreadable new photo should show the new member's initials.")
    }

    private func waitForDrawing(_ predicate: () -> Bool) async -> Bool {
        for _ in 0..<60 {
            if predicate() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }
}
