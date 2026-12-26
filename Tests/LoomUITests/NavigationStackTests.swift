import AppKit
import XCTest
import LoomCore
import LoomNavigation
@testable import LoomUI

private final class CurveScreen: LoomScreenHost {
    var insetsSeen: [CGFloat] = [], frames: [CGRect] = []
    override func updateContainerContentInsets(_ insets: NSEdgeInsets) {
        super.updateContainerContentInsets(insets)
        insetsSeen.append(containerContentInsets.bottom)
    }
    override func updateFrame(_ frame: CGRect, inset: CGFloat, curve: LoomCurve?) {
        super.updateFrame(frame, inset: inset, curve: curve)
        frames.append(view.frame)
    }
}

final class NavigationStackTests: XCTestCase {
    private final class Screen {}

    func testRemovingScreensAboveAMatchDisplaysTheMatch() {
        let navigation = LoomNavigationHost(LoomScreenHost(), nil)
        navigation.loadViewIfNeeded(NSRect(x: 0, y: 0, width: 800, height: 600))
        let chat = LoomScreenHost(), info = LoomScreenHost()
        for screen in [chat, info] {
            screen.readyOnce()
            navigation.push(screen, false)
        }
        XCTAssertTrue(navigation.controller === info)
        navigation.removeUntil { $0 === chat }
        XCTAssertEqual(navigation.stack.count, 2)
        XCTAssertTrue(navigation.controller === chat)
    }

    func testAPushThatAnotherOneReplacedIsNotShownWhenItsScreenGetsReady() {
        let navigation = LoomNavigationHost(LoomScreenHost(), nil)
        navigation.loadViewIfNeeded(NSRect(x: 0, y: 0, width: 800, height: 600))
        let chat = LoomScreenHost(), info = LoomScreenHost()
        info.readyOnce()
        _ = LoomController.waitUntilReady(chat) { navigation.push(info, false) }
        navigation.push(chat, false)
        chat.readyOnce()
        XCTAssertTrue(navigation.controller === info)
        XCTAssertEqual(navigation.stack.count, 2)
    }

    func testAScreenThatIsNotReadyInTimeIsShownOnce() {
        let navigation = LoomNavigationHost(LoomScreenHost(), nil)
        navigation.loadViewIfNeeded(NSRect(x: 0, y: 0, width: 800, height: 600))
        let chat = LoomScreenHost()
        navigation.push(chat, false)
        XCTAssertFalse(navigation.controller === chat)
        RunLoop.main.run(until: Date().addingTimeInterval(LoomNavigationHost.readinessGrace + 0.1))
        XCTAssertTrue(navigation.controller === chat)
        chat.readyOnce()
        XCTAssertEqual(navigation.stack.count, 2)
    }

    func testReplacementAndPopNeverDuplicateTheRoot() {
        let root = Screen(), chat = Screen(), settings = Screen(), child = Screen()
        let nav = LoomNavigationController(root: root)
        nav.push(chat)
        nav.push(settings)
        nav.push(child)
        nav.push(settings)
        XCTAssertTrue(nav.previous === child)
        XCTAssertEqual(nav.screens.count, 4)
        XCTAssertTrue(nav.pop() === settings)
        XCTAssertTrue(nav.replace(with: chat, above: root).first === child)
        nav.setRoot(settings)
        XCTAssertTrue(nav.previous === settings)
        XCTAssertTrue(nav.popToRoot().first === chat)
        XCTAssertNil(nav.pop())
        XCTAssertTrue(nav.screens.first === settings)
    }

    func testInsetsAndFramesReachAScreen() {
        let navigation = LoomNavigationHost(LoomScreenHost(), nil)
        navigation.loadViewIfNeeded(CGRect(x: 0, y: 0, width: 400, height: 600))
        let current = CurveScreen()
        navigation.stackInsert(current, at: 0)
        let insets = NSEdgeInsets(top: 0, left: 0, bottom: 34, right: 0), frame = CGRect(x: 0, y: 0, width: 300, height: 500)
        navigation.updateContainerContentInsets(insets)
        XCTAssertEqual(current.insetsSeen, [34])
        current.updateFrame(frame, inset: 0, curve: nil)
        XCTAssertEqual(current.frames, [frame])
    }

    func testTheHeaderOffsetComesWithItsCurve() {
        let navigation = LoomNavigationHost(LoomScreenHost(), nil), screen = LoomScreenHost()
        navigation.loadViewIfNeeded(CGRect(x: 0, y: 0, width: 400, height: 600))
        var curves: [LoomCurve?] = []
        screen.hostedHeaderOffset = { _, curve in curves.append(curve) }
        screen.readyOnce()
        navigation.push(screen, false)
        XCTAssertFalse(curves.isEmpty)
        XCTAssertTrue(curves.allSatisfy { $0 == nil })
    }
}
