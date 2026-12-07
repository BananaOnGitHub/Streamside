import XCTest
import UIKit

final class PlayerInputTests: XCTestCase {
    private var testedApp: XCUIApplication?
    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0, let app = testedApp {
            print("PLAYER_FAILURE_SNAPSHOT\n" + app.debugDescription)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Owned fixture failure"; screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        super.tearDown()
    }
    private func dismissPopover(_ element: XCUIElement, in app: XCUIApplication) {
        // Tap actual empty space below the fixture. An obscured underlying
        // label can have a {-1,-1} accessibility hit point while modal.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        assertDismissed(element)
    }
    private func assertDismissed(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed,
            "The dismissed control must leave the accessibility hierarchy", file: file, line: line)
    }
    private func tapPanelPreview(in app: XCUIApplication, above openLink: XCUIElement) {
        let webPreview = app.descendants(matching: .any)["profile.link-preview"].firstMatch
        if webPreview.exists && webPreview.isHittable {
            webPreview.tap()
        } else {
            // UIKit may hide a context preview's subviews from accessibility.
            // Tap inside the large card above the separate Open link row.
            openLink.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.0))
                .withOffset(CGVector(dx: 0, dy: -110)).tap()
        }
    }

    func testChannelProfile() {
        continueAfterFailure = false
        let app = XCUIApplication(); testedApp = app;app.launchArguments = ["--profile"];app.launch()
        let openProfile = app.buttons["Open fixture profile"]
        XCTAssertTrue(openProfile.waitForExistence(timeout: 5))
        openProfile.tap()
        let following = app.buttons["Following"]
        XCTAssertTrue(following.waitForExistence(timeout: 8))
        let subscribe = app.buttons["Subscription"]
        XCTAssertTrue(subscribe.isEnabled)
        XCTAssertEqual(subscribe.value as? String, "Subscribed")
        let followers = app.staticTexts["profile.followers"]
        XCTAssertTrue(followers.exists)
        XCTAssertLessThan(followers.frame.maxX, following.frame.minX)
        XCTAssertEqual(followers.frame.midY, following.frame.midY, accuracy: 4)
        let notifications = app.buttons["Channel notifications"]
        XCTAssertLessThan(notifications.frame.maxX, subscribe.frame.minX)
        XCTAssertEqual(following.frame.midY, subscribe.frame.midY, accuracy: 1)
        XCTAssertEqual(notifications.frame.midY, subscribe.frame.midY, accuracy: 1)
        subscribe.tap()
        let manage = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Manage on Twitch")).firstMatch
        XCTAssertTrue(manage.waitForExistence(timeout: 3))
        dismissPopover(manage, in: app)
        let preview = app.descendants(matching: .any)["profile.fixture-preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        for frame in [following.frame, subscribe.frame, app.segmentedControls["profile.tabs"].frame, preview.frame] {
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX)
        }
        XCTAssertEqual(preview.frame.width / preview.frame.height, 16.0 / 9.0, accuracy: 0.02)
        let streamDetails = app.staticTexts["profile.stream-details"]
        XCTAssertTrue(streamDetails.exists)
        XCTAssertTrue(streamDetails.label.contains("A long live category name"))
        XCTAssertGreaterThan(streamDetails.frame.minY, preview.frame.maxY)
        following.tap()
        let confirm = app.buttons["profile.unfollow-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        dismissPopover(confirm, in: app)
        XCTAssertTrue(following.exists)
        app.buttons["Channel notifications"].tap()
        for title in ["Personalized", "Always", "Go Live Only", "Off"] { XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3)) }
        app.buttons["Always"].tap()
        following.tap();XCTAssertTrue(confirm.waitForExistence(timeout: 3));confirm.tap()
        XCTAssertTrue(app.buttons["Follow"].waitForExistence(timeout: 5))
        let tabs = app.segmentedControls["profile.tabs"]
        let rail = app.scrollViews["profile.social-links"]
        XCTAssertTrue(rail.waitForExistence(timeout: 5))
        let lastSocial = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Fixture social link 5")).firstMatch
        XCTAssertFalse(lastSocial.isHittable)
        let homeOrigin = preview.frame.origin
        for _ in 0..<3 {
            if lastSocial.isHittable { break }
            rail.swipeLeft()
        }
        XCTAssertTrue(lastSocial.isHittable, "The social links must scroll to their last item")
        XCTAssertTrue(tabs.buttons["Home"].isSelected, "Swiping the social rail must not change tabs")
        XCTAssertEqual(preview.frame.minX, homeOrigin.x, accuracy: 1)
        XCTAssertEqual(preview.frame.minY, homeOrigin.y, accuracy: 1)
        let pageY = (tabs.frame.maxY - app.frame.minY + 40) / app.frame.height
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: pageY))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: pageY))
        let partial = app.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: pageY))
        right.press(forDuration: 0.05, thenDragTo: partial)
        XCTAssertTrue(tabs.buttons["Home"].isSelected, "A short drag must settle back on Home")
        XCTAssertTrue(preview.isHittable, "Cancelled swipe must restore Home interaction")
        right.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(tabs.buttons["About"].isSelected, "Swipe left must select About")
        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(tabs.buttons["Home"].isSelected, "Swipe right must select Home")
        tabs.buttons["About"].tap()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Fixture panel"].waitForExistence(timeout: 3))
        let credits = app.descendants(matching: .any)["profile.markdown-link-text"].firstMatch
        XCTAssertTrue(credits.exists)
        let heading = app.staticTexts["profile.panel-heading"]
        XCTAssertTrue(heading.exists)
        XCTAssertEqual(heading.label, "Panel notes")
        let artwork = app.descendants(matching: .any)["profile.panel-image-link"].firstMatch
        XCTAssertTrue(artwork.waitForExistence(timeout: 5))
        let artworkFrame = artwork.frame
        XCTAssertGreaterThan(artworkFrame.width, 0)
        XCTAssertEqual(artworkFrame.width / max(1, artworkFrame.height), 2.0 / 3.0, accuracy: 0.03)
        XCTAssertFalse(app.buttons["Open panel link"].exists)
        let destination = app.staticTexts["profile.opened-link"]
        XCTAssertTrue(artwork.isHittable)
        artwork.tap()
        wait(destination, label: "Opened 1: https://example.invalid/artwork")
        artwork.press(forDuration: 1.2)
        let openLink = app.buttons["Open link"]
        XCTAssertTrue(openLink.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.label, "Opened 1: https://example.invalid/artwork", "Holding must not open the browser")
        tapPanelPreview(in: app, above: openLink)
        wait(destination, label: "Opened 2: https://example.invalid/artwork")
        for _ in 0..<3 {
            if credits.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(credits.isHittable)
        let creditLink = credits.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        creditLink.tap()
        wait(destination, label: "Opened 3: https://example.invalid/credits")
        creditLink.press(forDuration: 1.2)
        XCTAssertTrue(openLink.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.label, "Opened 3: https://example.invalid/credits")
        tapPanelPreview(in: app, above: openLink)
        wait(destination, label: "Opened 4: https://example.invalid/credits")
        let trailingCredit = credits.coordinate(withNormalizedOffset: CGVector(dx: 0.27, dy: 0.5))
        trailingCredit.press(forDuration: 1.2)
        XCTAssertTrue(openLink.waitForExistence(timeout: 5), "The link must also preview near its trailing glyphs")
        XCTAssertEqual(destination.label, "Opened 4: https://example.invalid/credits")
        tapPanelPreview(in: app, above: openLink)
        wait(destination, label: "Opened 5: https://example.invalid/credits")
        app.buttons["Close profile"].tap()
        XCTAssertTrue(openProfile.waitForExistence(timeout: 5))
        openProfile.tap()
        XCTAssertTrue(app.buttons["Close profile"].waitForExistence(timeout: 5))
        // Existence of the close button is not proof UIKit has completed
        // its push. The production navigation owner must admit back gestures.
        let ready = app.staticTexts["profile.navigation-ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 10), "The native profile push must settle")
        XCTAssertEqual(ready.value as? String, "Interactive edge ready", "The actual edge back recognizer must be enabled without competing stock gestures")
        let biography = app.staticTexts["Fixture biography"]
        XCTAssertTrue(biography.waitForExistence(timeout: 5))
        // The previous fixed y=0.42 landed on the nested social links rail.
        // Start at the actual leading edge alongside the plain biography,
        // outside both the rail and ProfileTabSwipe's 28pt exclusion.
        let frame = app.frame
        let y = (biography.frame.midY - frame.minY) / frame.height
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 12 / frame.width, dy: y))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: y)))
        XCTAssertTrue(app.buttons["Close profile"].waitForExistence(timeout: 10), "A short interactive edge drag must cancel back to the profile")
        XCTAssertFalse(openProfile.isHittable)
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: y)))
        let popped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: openProfile)
        XCTAssertEqual(XCTWaiter.wait(for: [popped], timeout: 10), .completed, "An edge swipe must pop the profile")
        assertDismissed(app.buttons["Close profile"])
        app.terminate()
        app.launchArguments = ["--profile", "--profile-relationship-failure"]
        app.launch()
        XCTAssertTrue(openProfile.waitForExistence(timeout: 5))
        openProfile.tap()
        XCTAssertTrue(app.staticTexts["Follow and notification settings could not be loaded."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Fixture biography"].exists)
        XCTAssertFalse(app.buttons["Follow"].isEnabled)
        XCTAssertFalse(app.buttons["Channel notifications"].isEnabled)
        app.segmentedControls["profile.tabs"].buttons["About"].tap()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Fixture panel"].waitForExistence(timeout: 3))
        print("CHANNEL_PROFILE_UI PASS: production Home/About, web subscription popover, compact header, stream details, decoded tall panel artwork, image link tap and preview commit, Markdown block styling, link tap and preview commits, isolated social scroll, tab swipes, notification menu, confirmed unfollow and navigation pop")
    }
    func testProfilePreviews() {
        continueAfterFailure = false
        let app = XCUIApplication()
        testedApp = app
        app.launchArguments = ["--profile", "--profile-artwork"]
        app.launch()
        let profile = app.buttons["Open fixture profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()

        let social = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Fixture social link 1")).firstMatch
        XCTAssertTrue(social.waitForExistence(timeout: 8))
        let destination = app.staticTexts["profile.opened-link"]
        social.tap()
        wait(destination, label: "Opened 1: https://example.invalid/social-1")
        social.press(forDuration: 1.2)
        let openLink = app.buttons["Open link"]
        XCTAssertTrue(openLink.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.label, "Opened 1: https://example.invalid/social-1")
        tapPanelPreview(in: app, above: openLink)
        wait(destination, label: "Opened 2: https://example.invalid/social-1")

        let openImage = app.buttons["Open image"]
        let canvas = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Image canvas")).firstMatch
        let done = app.buttons["profile.artwork-done"]
        let share = app.buttons["profile.artwork-share"]
        let back = app.buttons["Close profile"]
        for artworkID in ["profile.banner", "profile.avatar"] {
            let artwork = app.descendants(matching: .any)[artworkID].firstMatch
            XCTAssertTrue(artwork.waitForExistence(timeout: 5))
            // Avoid the back button overlay at the banner's upper left.
            artwork.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.48)).press(forDuration: 1.2)
            XCTAssertTrue(openImage.waitForExistence(timeout: 6), artworkID)
            XCTAssertFalse(canvas.exists, "Holding should show a preview before opening the native viewer")
            openImage.tap()
            XCTAssertTrue(canvas.waitForExistence(timeout: 10), "Quick Look must render the actual image for " + artworkID)
            XCTAssertGreaterThan(canvas.frame.width, 0)
            XCTAssertGreaterThan(canvas.frame.height, 0)
            XCTAssertTrue(share.isHittable, "The image viewer must offer a visible Share control")
            XCTAssertTrue(done.isHittable, "The image viewer must offer a visible Done control")
            XCTAssertFalse(back.exists, "The underlying glass back button must be removed while viewing artwork")
            done.tap()
            assertDismissed(canvas)
            assertDismissed(done)
            XCTAssertTrue(back.waitForExistence(timeout: 5), "Closing the viewer must leave the profile open")
            XCTAssertTrue(app.segmentedControls["profile.tabs"].buttons["Home"].isSelected)
        }
        back.tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5), "A separate tap can still close the profile")
        print("PROFILE_PREVIEWS PASS: short social tap, long hold and WebKit preview commit, banner and avatar system viewer with Share")
    }

    func testChatCatchUp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        testedApp = app
        app.launchArguments = ["--chat-reading"]
        app.launch()

        let chat = app.scrollViews["chat.transcript"]
        let info = app.staticTexts["Fixture stream info"]
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        let last = app.staticTexts["Reader: Message 60"]
        let initialViewport = chat.frame
        let expandedTop = initialViewport.minY
        let live = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard last.exists else { return false }
            let frame = last.frame
            return !frame.isEmpty && initialViewport.contains(frame) && initialViewport.maxY - frame.maxY < 24
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [live], timeout: 15), .completed)

        // Exercise a deterministic finger drag in uncovered transcript space.
        // The generic element swipe can start on a row or outside its clipped
        // viewport and previously returned with no change in scroll offset.
        let start = chat.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.17))
        let finish = chat.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.84))
        start.press(forDuration: 0.08, thenDragTo: finish)
        // Geometry is measured by the owned fixture from the actual
        // ScrollView. A 44pt gap is larger than the 18pt final plain row;
        // this proves that row is offscreen even when AX virtualizes it.
        let readPosition = app.staticTexts["chat.fixture.read-position"]
        wait(readPosition, label: "Paused away from live edge", timeout: 15)
        let pill = app.buttons["chat.catch-up"]
        XCTAssertFalse(pill.exists, "Scrolling alone must not show a notification")
        let cancelReply = app.buttons["chat.reply.cancel"]
        XCTAssertFalse(cancelReply.exists, "A vertical drag must not select a chat reply")

        let receive = app.buttons["Receive 3 messages"]
        receive.tap()
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        wait(pill, label: "3 new messages")
        wait(readPosition, label: "Paused away from live edge", timeout: 15)

        let toggle = app.buttons["Toggle controls"]
        toggle.tap()
        let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            chat.frame.minY < expandedTop - 40
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 5), .completed)
        XCTAssertTrue(pill.isHittable)
        pill.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        assertDismissed(pill)
        wait(readPosition, label: "Following live edge", timeout: 15)
        // Chat rows and the marker are display-only. XCUIElement.hittable
        // computes a tap target and can time out even when the row is visible.
        // Assert real viewport containment instead, including the bottom edge
        // of the latest row rather than mere accessibility-tree existence.
        let viewport = chat.frame
        func atLiveEdge(_ message: XCUIElement) -> Bool {
            guard message.exists else { return false }
            let frame = message.frame
            return !frame.isEmpty && viewport.contains(frame) && viewport.maxY - frame.maxY < 24
        }
        let newest = app.staticTexts["Reader: Message 63"]
        let caughtUp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            atLiveEdge(newest)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [caughtUp], timeout: 15), .completed,
                       "Catch-up must reveal the latest message at the transcript's live edge")
        let marker = app.descendants(matching: .any)["chat.new-messages"].firstMatch
        XCTAssertTrue(marker.exists)
        XCTAssertFalse(marker.frame.isEmpty)
        XCTAssertTrue(viewport.contains(marker.frame))
        XCTAssertLessThan(marker.frame.maxY, newest.frame.minY)

        receive.tap()
        let subsequent = app.staticTexts["Reader: Message 66"]
        let following = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            atLiveEdge(subsequent)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [following], timeout: 5), .completed,
                       "Incoming messages must keep the latest row at the live edge")
        XCTAssertFalse(pill.exists)
        let highlight = app.descendants(matching: .any)["chat.first-time-chatter"].firstMatch
        XCTAssertTrue(highlight.waitForExistence(timeout: 5))
        let firstMessage = app.staticTexts["Reader: Message 65"]
        XCTAssertTrue(firstMessage.exists, "Highlight must not replace the message text")
        let badge = app.descendants(matching: .any)["chat.first-message-badge"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "First-time message must display the tilted #1 badge")
        XCTAssertGreaterThan(badge.frame.midX, highlight.frame.midX)
        XCTAssertLessThan(badge.frame.midY, firstMessage.frame.midY)
        XCTAssertTrue(chat.frame.contains(firstMessage.frame) && chat.frame.contains(subsequent.frame))
        XCTAssertEqual(subsequent.frame.minX, app.frame.minX + 38, accuracy: 2,
                       "Chat keeps its 14pt leading gutter with the player controls collapsed")
        let screenBounds = app.frame
        guard let screenshot = app.screenshot().image.cgImage else { XCTFail("Missing fixture screenshot"); return }
        // Both messages are short and from the same synthetic user. Sample
        // the far end of the row, away from text, avatar and scroll indicator.
        let x = chat.frame.maxX - 27
        guard let colored = screenPixel(CGPoint(x: x, y: firstMessage.frame.midY), bounds: screenBounds, image: screenshot),
              let ordinary = screenPixel(CGPoint(x: x, y: subsequent.frame.midY), bounds: screenBounds, image: screenshot) else {
            XCTFail("First-message and normal row pixels must be visible"); return
        }
        let difference = zip(colored.prefix(3), ordinary.prefix(3)).map { abs(Int($0.0) - Int($0.1)) }.max() ?? 0
        XCTAssertGreaterThanOrEqual(difference, 9, "The actual row background must stand out; the next message from the same user does not")
        print("FIRST_CHATTER_BADGE PASS: #1 at the upper-right corner of the marked row")
        print("FIRST_CHATTER_HIGHLIGHT PASS: explicit IRC flag, unchanged message text and distinct rendered row background")
        toggle.tap()
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard abs(chat.frame.minY - expandedTop) < 2, subsequent.exists else { return false }
            return abs(subsequent.frame.minX - screenBounds.minX - 38) <= 2
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 15), .completed,
                       "The controls must expand while keeping the chat text at its original inset")
        let multiline = app.textViews["chat.message-input"]
        let singleLine = app.textFields["chat.message-input"]
        let input = multiline.exists ? multiline : singleLine.exists ? singleLine : app.descendants(matching: .any)["chat.message-input"].firstMatch
        let send = app.buttons["chat.send"]
        XCTAssertTrue(input.isHittable)
        XCTAssertFalse(send.exists, "The send button starts out hidden")
        let singleLineHeight = input.frame.height
        let wrappedDraft = "Hello chat this is a longer fixture message that should wrap onto several lines while keeping the composer compact."
        input.tap()
        input.typeText(wrappedDraft)
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        // Reading an XCTest frame makes a remote accessibility snapshot.
        // Reuse a single measurement per poll so a busy keyboard/transcript
        // hierarchy cannot consume the entire settling allowance in two reads.
        var wrappedHeight = singleLineHeight
        let wrapped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            wrappedHeight = input.frame.height
            return wrappedHeight > singleLineHeight + 12 && wrappedHeight <= singleLineHeight + 56
        }, object: nil)
        let wrapResult = XCTWaiter.wait(for: [wrapped], timeout: 15)
        XCTAssertEqual(wrapResult, .completed, "Composer should grow to a bounded multiline field (initial: \(singleLineHeight), observed: \(wrappedHeight))")
        XCTAssertEqual(toggle.value as? String, "Editing chat")
        let keyboard = app.keyboards.firstMatch
        let keyboardWasVisible = keyboard.exists
        chat.tap()
        let dismissedKeyboard = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Reading chat"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissedKeyboard], timeout: 5), .completed)
        if keyboardWasVisible { assertDismissed(keyboard) }
        XCTAssertEqual(input.value as? String, wrappedDraft, "Dismissal keeps the complete wrapped draft")

        func swipeToReply() {
            let bounds = app.frame
            let message = subsequent.frame
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let y = message.midY - bounds.minY
            let leading = origin.withOffset(CGVector(dx: 70, dy: y))
            let trailing = origin.withOffset(CGVector(dx: 200, dy: y))
            leading.press(forDuration: 0.08, thenDragTo: trailing)
            XCTAssertTrue(cancelReply.waitForExistence(timeout: 10))
            wait(app.staticTexts["chat.reply.author"], label: "Replying to Reader")
            wait(app.staticTexts["chat.reply.excerpt"], label: "Message 66")
        }
        swipeToReply()
        cancelReply.tap()
        assertDismissed(cancelReply)
        XCTAssertEqual(input.value as? String, wrappedDraft, "Cancel reply preserves the draft")
        swipeToReply()

        let buttonSize = send.frame.size
        send.press(forDuration: 0.6)
        let loading = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Sending"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [loading], timeout: 5), .completed)
        let clearedDraft = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let value = input.value as? String
            return value == nil || value == "" || value == "Send a message"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [clearedDraft], timeout: 10), .completed,
            "The submitted draft should clear while the server reply is still pending")
        XCTAssertTrue(send.isEnabled, "The glass button retains its interaction state while awaiting delivery")
        XCTAssertEqual(send.frame.width, buttonSize.width, accuracy: 1)
        XCTAssertEqual(send.frame.height, buttonSize.height, accuracy: 1)
        app.buttons["Confirm delivery"].tap()
        assertDismissed(send)
        assertDismissed(cancelReply)
        chat.tap() // Replying focuses the composer. Restore the reading viewport.
        print("CHAT_REPLY PASS: directional swipe, correct parent and excerpt, cancel keeps draft, one confirmed reply")
        XCTAssertEqual(receive.value as? String, "Animated variable-aspect artwork ready")
        receive.tap()
        // After composer dismissal the viewport can still change while
        // the lazy transcript materializes the first rich row. Compare
        // against current geometry, not a snapshot preceding that layout.
        func richRowAtLiveEdge(_ label: String) -> XCUIElement {
            let row = app.otherElements.matching(NSPredicate(format: "label == %@", label)).firstMatch
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard row.exists else { return false }
                let frame = row.frame, viewport = chat.frame
                return !frame.isEmpty && viewport.contains(frame) && viewport.maxY - frame.maxY < 24
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 15), .completed,
                           "The entire rich row must be visible at the live edge: " + label)
            return row
        }
        let rich = richRowAtLiveEdge("Reader: FixtureWave Themed100")
        let richViewport = chat.frame
        // The real UIKit image views must honor the inline frame rather than
        // drawing at their 84x42 decoded dimensions on top of adjacent words.
        let images = rich.images.allElementsBoundByIndex.map(\.frame).sorted { $0.minX < $1.minX }
        XCTAssertEqual(images.count, 2)
        guard images.count == 2 else { return }
        for frame in images {
            XCTAssertFalse(frame.isEmpty)
            XCTAssertTrue(richViewport.contains(frame))
            XCTAssertEqual(frame.width / frame.height, 2, accuracy: 0.08)
            XCTAssertLessThan(frame.height, 36, "Artwork must use its scaled inline height")
        }
        XCTAssertLessThanOrEqual(images[0].maxX, images[1].minX + 1)
        let author = rich.staticTexts["Reader: "]
        let amount = rich.staticTexts["100"]
        XCTAssertTrue(author.exists)
        XCTAssertTrue(amount.exists)
        XCTAssertLessThanOrEqual(author.frame.maxX, images[0].minX + 1)
        XCTAssertLessThanOrEqual(images[1].maxX, amount.frame.minX + 1)
        // A new square emote and cheer enter the transcript before their
        // local images are delivered. Neither raw token may flash as text,
        // and the amount and artwork slots must keep their exact positions.
        receive.tap()
        let square = richRowAtLiveEdge("Reader: SquareWave Square100")
        let squareViewport = chat.frame
        let pendingSlots = square.images.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(pendingSlots.count, 2)
        guard pendingSlots.count == 2 else { return }
        let pendingFrames = pendingSlots.map(\.frame)
        XCTAssertTrue(pendingSlots.allSatisfy { $0.value as? String == "Artwork pending" })
        XCTAssertTrue(pendingFrames.allSatisfy { !$0.isEmpty && squareViewport.contains($0) && abs($0.width - $0.height) < 1 })
        XCTAssertFalse(square.staticTexts["SquareWave"].exists)
        XCTAssertFalse(square.staticTexts["Square100"].exists)
        let squareAmount = square.staticTexts["100"]
        XCTAssertTrue(squareAmount.exists)
        let initialAmountFrame = squareAmount.frame
        let initialRow = square.frame
        app.buttons["Load artwork"].tap()
        let loadedSlots = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let slots = square.images.allElementsBoundByIndex
            return slots.count == 2 && slots.allSatisfy { $0.value as? String == "Artwork loaded" }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loadedSlots], timeout: 5), .completed)
        let loadedFrames = square.images.allElementsBoundByIndex.map(\.frame).sorted { $0.minX < $1.minX }
        XCTAssertEqual(loadedFrames, pendingFrames, "Square artwork must fill its reserved inline slots without reflow")
        XCTAssertEqual(squareAmount.frame, initialAmountFrame)
        XCTAssertEqual(square.frame, initialRow)
        print("CHAT_RICH_TEXT PASS: variable GIF and WebP timing, nonsquare inline artwork, accessible original message, pending slots fill without text flash or reflow")
        app.buttons["Receive burst"].tap()
        let burstLast = app.staticTexts["Reader: Message 1096"]
        let burstVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard burstLast.exists else { return false }
            let frame = burstLast.frame, currentViewport = chat.frame
            return !frame.isEmpty && currentViewport.contains(frame) && currentViewport.maxY - frame.maxY < 24
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [burstVisible], timeout: 15), .completed,
            "A burst of 1024 messages must remain at the actual live edge while the controls and info collapse")
        print("CHAT_BURST PASS: coalesced 1024 incoming fixture messages while collapsing controls; latest row at live edge")
        print("CHAT_CATCH_UP PASS: read position, unread count, catch-up line, live follow, synchronized info layout, tap keyboard dismissal, and stable composer send")
    }

    func testMiniPlayerDock() {
        continueAfterFailure = false
        let app = XCUIApplication(); testedApp = app
        app.launchArguments = ["--mini-player"]; app.launch()
        let open = app.buttons["dock.fixture.open"]
        let followed = app.buttons["dock.followed"], search = app.buttons["dock.search"]
        let minimize = app.buttons["dock.fixture.minimize"], mini = app.buttons["dock.expand"], stop = app.buttons["dock.stop"]
        let ownership = app.staticTexts["dock.fixture.ownership"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5)); XCTAssertTrue(followed.exists)
        XCTAssertTrue(search.exists); XCTAssertFalse(search.isEnabled)
        open.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5)); assertDismissed(search)
        wait(ownership, label: "Starts: 1; same surface: yes")
        let canvas = app.buttons["player.video"].firstMatch
        let header = app.staticTexts["dock.fixture.geometry"]
        let title = app.staticTexts["dock.fixture.title"]
        let status = app.staticTexts["dock.fixture.status"]
        let composer = app.textFields["dock.fixture.composer"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 5)); XCTAssertTrue(composer.isHittable)
        let initialHeader = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            header.exists && header.value as? String == "Video matches header"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [initialHeader], timeout: 5), .completed)
        let fullWidth = canvas.frame.width
        XCTAssertTrue(title.exists && status.exists)
        XCTAssertGreaterThan(title.frame.minY, header.frame.maxY - 1)
        XCTAssertGreaterThan(status.frame.minY, title.frame.maxY - 1)
        composer.tap()
        // Verify native media and the controls share one reduced rectangle,
        // even if a hardware keyboard requires the owned short-viewport fixture.
        var lastKeyboardLayout = "No settled frames sampled"
        let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard canvas.exists else { return false }
            let videoFrame = canvas.frame
            guard videoFrame.height > 0, videoFrame.width < fullWidth - 15 else {
                lastKeyboardLayout = "Video \(videoFrame), full width \(fullWidth)"
                return false
            }
            guard header.exists, title.exists else { return false }
            // Each frame read can require a remote accessibility snapshot.
            // Reuse the measured rectangles for all comparisons in this poll.
            let headerFrame = header.frame
            let titleFrame = title.frame
            let alignment = header.value as? String
            lastKeyboardLayout = "Video \(videoFrame), header \(headerFrame), title \(titleFrame), \(alignment ?? "no alignment value")"
            return abs(videoFrame.width / videoFrame.height - 16.0 / 9.0) < 0.08 &&
                headerFrame.minY >= videoFrame.maxY - 1 && alignment == "Video matches header" &&
                abs(headerFrame.midY - titleFrame.midY) < 5 && titleFrame.minX > headerFrame.maxX - 1
        }, object: nil)
        let keyboardLayout = XCTWaiter.wait(for: [resized], timeout: 15)
        XCTAssertEqual(keyboardLayout, .completed,
            "Keyboard-sized video and controls must stay aligned, with a single detail row. \(lastKeyboardLayout)")
        // Scroll the actual compact details (not the chat or feed) to reach the status.
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let windowFrame = app.frame
        let compactRowMidY = title.frame.midY
        let rowY = compactRowMidY - windowFrame.minY
        let leading = origin.withOffset(CGVector(dx: windowFrame.width * 0.12, dy: rowY))
        let trailing = origin.withOffset(CGVector(dx: windowFrame.width * 0.88, dy: rowY))
        trailing.press(forDuration: 0.08, thenDragTo: leading)
        var lastStatusFrame = CGRect.zero
        let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard status.exists else { return false }
            lastStatusFrame = status.frame
            return lastStatusFrame.width > 0 && lastStatusFrame.minX >= windowFrame.minX - 1 &&
                lastStatusFrame.maxX <= windowFrame.maxX + 1 && abs(lastStatusFrame.midY - compactRowMidY) < 5
        }, object: nil)
        let scrollResult = XCTWaiter.wait(for: [scrolled], timeout: 15)
        XCTAssertEqual(scrollResult, .completed,
            "Compact status must be reachable by scrolling horizontally. Last status frame: \(lastStatusFrame)")
        app.buttons["Dismiss fixture keyboard"].tap()
        let restoredHeader = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard abs(canvas.frame.width - fullWidth) < 2,
                  header.value as? String == "Video matches header" else { return false }
            let titleFrame = title.frame
            return titleFrame.minY >= header.frame.maxY - 1 && status.frame.minY >= titleFrame.maxY - 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restoredHeader], timeout: 15), .completed)
        let unzoomed = canvas.frame
        let samplePoint = CGPoint(x: unzoomed.minX + unzoomed.width * 0.04, y: unzoomed.midY)
        guard let before = app.screenshot().image.cgImage,
              let fullPixel = screenPixel(samplePoint, bounds: app.frame, image: before) else {
            XCTFail("Missing full-size video edge sample"); return
        }
        XCTAssertGreaterThan(fullPixel[0], 200); XCTAssertGreaterThan(fullPixel[1], 200)
        XCTAssertLessThan(fullPixel[2], 100, "The full-size edge patch must be yellow before pinching")
        canvas.pinch(withScale: 2.5, velocity: 2)
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let text = canvas.value as? String, let scale = Double(text.dropLast()) else { return false }
            return scale > 1.4 && scale <= 4
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 10), .completed,
            "A real pinch on the theatre must zoom the video and preserve its hit surface")
        XCTAssertEqual(canvas.frame.width, unzoomed.width, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, unzoomed.height, accuracy: 1)
        guard let after = app.screenshot().image.cgImage,
              let croppedPixel = screenPixel(samplePoint, bounds: app.frame, image: after) else {
            XCTFail("Missing zoomed video edge sample"); return
        }
        let pixelChange = zip(fullPixel.prefix(3), croppedPixel.prefix(3)).map { abs(Int($0.0) - Int($0.1)) }.max() ?? 0
        XCTAssertGreaterThan(pixelChange, 35, "Zoom must actually crop the native media's edge patch")
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 5)); XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "The X must appear after the dock's arrival animation")
        let aboveBar = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            mini.frame.maxY < followed.frame.minY && abs(mini.frame.width / mini.frame.height - 4.0 / 3.0) < 0.08
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [aboveBar], timeout: 5), .completed)
        let regular = mini.frame
        // Push the actual nested UIKit browser while the primary keeps its
        // original surface. Both the bottom bar and MiniPlayer stay mounted.
        let profile = app.buttons["Open dock fixture profile"]
        XCTAssertTrue(profile.isHittable); profile.tap()
        let closeProfile = app.buttons["Close dock fixture profile"]
        XCTAssertTrue(closeProfile.waitForExistence(timeout: 5))
        let concurrent = app.staticTexts["Primary playing; secondary muted"]
        XCTAssertTrue(concurrent.waitForExistence(timeout: 5))
        // The profile can become accessible before the UIKit transition.
        // Stop has a separate coordinate test below: its accessibility frame
        // lies within the video frame, but its actual touch region does not.
        for (control, name) in [(mini, "MiniPlayer"), (followed, "Followed tab")] {
            let reachable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [reachable], timeout: 8), .completed, "\(name) must be reachable over the profile")
        }
        XCTAssertEqual(mini.frame.width, regular.width, accuracy: 2)
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertEqual(stop.frame.width, 44, accuracy: 2)
        XCTAssertEqual(stop.frame.height, 44, accuracy: 2)
        app.buttons["Remember profile state"].tap()
        let retainedProfile = app.buttons["Profile state retained"]
        XCTAssertTrue(retainedProfile.waitForExistence(timeout: 5))
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5)); assertDismissed(mini)
        waitValue(canvas, value: "1.00x")
        print("THEATRE_ZOOM PASS: real pinch, cropped UIKit media, unchanged viewport/player, dock resets zoom")
        XCTAssertTrue(app.staticTexts["Profile preview suspended"].waitForExistence(timeout: 5))
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(retainedProfile.waitForExistence(timeout: 5), "Dock expansion must return to the same profile")
        XCTAssertTrue(concurrent.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Profile preview starts: 2"].exists)
        let profileVideo = app.buttons["Watch profile fixture video"]
        XCTAssertTrue(profileVideo.isHittable); profileVideo.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5)); assertDismissed(mini)
        XCTAssertTrue(app.staticTexts["Profile Watch transferred same player"].waitForExistence(timeout: 5))
        wait(ownership, label: "Starts: 1; same surface: yes")
        waitValue(header, value: "Video matches header")
        minimize.tap()
        let notice = app.descendants(matching: .any)["profile.already-playing"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "Returning to the currently playing profile must show the notice")
        XCTAssertTrue(retainedProfile.exists)
        XCTAssertFalse(concurrent.exists)
        XCTAssertFalse(profileVideo.exists)
        XCTAssertTrue(app.staticTexts["Profile preview starts: 2"].exists, "Do not allocate another player on the current stream's profile")
        app.buttons["profile.watch"].tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5))
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(retainedProfile.exists)
        XCTAssertTrue(app.staticTexts["Profile preview starts: 2"].exists)
        // A real touch on the visible close glyph must stop the player,
        // rather than expand the video beneath it, and leave the profile open.
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertDismissed(mini); assertDismissed(stop)
        XCTAssertFalse(minimize.exists, "Stop must not trigger Expand")
        XCTAssertTrue(retainedProfile.exists)
        XCTAssertTrue(profileVideo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Profile preview starts: 3"].exists)
        // Watch from the remaining profile without a primary: keep exercising
        // the original dock checks with the newly promoted actual surface.
        profileVideo.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5))
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(retainedProfile.exists)
        XCTAssertTrue(app.staticTexts["Profile preview starts: 3"].exists)
        print("PROFILE_RETAINED_PLAYBACK PASS: dock overlay and secondary Watch preserve the mounted profile; covered preview stopped; matching dock notice reopens without a second preview; physical Stop tap retains profile")
        closeProfile.tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5)); assertDismissed(closeProfile)
        wait(ownership, label: "Starts: 1; same surface: yes")
        // The anchored preview overlays the entire persistent stage (including
        // the dock); its independent secondary is muted until explicit Watch.
        let thumbnail = app.buttons["Preview dock fixture stream"]
        XCTAssertTrue(thumbnail.isHittable); thumbnail.press(forDuration: 0.7)
        XCTAssertTrue(concurrent.waitForExistence(timeout: 5))
        let previewWatch = app.buttons["quicklook.watch"]
        XCTAssertTrue(previewWatch.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)).tap()
        assertDismissed(previewWatch)
        XCTAssertTrue(mini.isHittable)
        wait(ownership, label: "Starts: 1; same surface: yes")
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5)); assertDismissed(mini)
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 5)); XCTAssertTrue(search.waitForExistence(timeout: 5))
        // The feed is behind a large dock; begin the gesture in uncovered rows.
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.43))
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.17))
        top.press(forDuration: 0.08, thenDragTo: upper)
        assertDismissed(search)
        let compactGeometry = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            mini.exists && followed.exists && followed.frame.maxX < mini.frame.minX &&
                mini.frame.width < regular.width - 15 && abs(mini.frame.width / mini.frame.height - 4.0 / 3.0) < 0.08
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [compactGeometry], timeout: 5), .completed)
        // Track actual list container height and bottom content inset through
        // the scroll-driven dock transition, including intermediate changes.
        let feedViewport = app.staticTexts.matching(NSPredicate(format: "label == %@", "Viewport unchanged")).firstMatch
        wait(feedViewport, label: "Viewport unchanged")
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 5)); assertDismissed(mini)
        wait(ownership, label: "Starts: 1; same surface: yes")
        minimize.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        top.press(forDuration: 0.08, thenDragTo: upper)
        assertDismissed(search)
        followed.tap(); XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertDismissed(mini); assertDismissed(stop)
        XCTAssertTrue(followed.exists); XCTAssertTrue(search.exists)
        // Query the visible retirement label directly. SwiftUI safe-area
        // inset accessibility can inherit a List's identifier after scrolling.
        // The fixture emits this text only after the native facade reaches 0.
        let retirement = app.staticTexts.matching(NSPredicate(format: "label == %@", "Stream retired")).firstMatch
        XCTAssertTrue(retirement.waitForExistence(timeout: 5))
        XCTAssertEqual(retirement.label, "Stream retired")
        print("MINI_PLAYER_DOCK PASS: persistent profile and blurred Quick Look dock, concurrent muted preview, aligned keyboard-sized video, scrollable details, live surface identity, expanded and compact tap targets, aspect ratio, scroll collapse and faded stop")
    }

    func testMarkedContentConsent() {
        continueAfterFailure = false
        let editor = XCUIApplication(); testedApp = editor
        editor.launchArguments = ["--local-test-editor"]; editor.launch()
        let editorRow = editor.buttons["Local test stream"]
        let enabled = editor.switches["Show local test stream"]
        func openEditor(rootStatus: XCUIElement) {
            XCTAssertTrue(editorRow.waitForExistence(timeout: 5))
            let reachable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: editorRow)
            XCTAssertEqual(XCTWaiter.wait(for: [reachable], timeout: 5), .completed)
            // Use the actual visible leading text rather than an AX-selected
            // mid-row hit point on the cold List/NavigationLink layout.
            editorRow.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.5)).tap()
            if !enabled.waitForExistence(timeout: 5) {
                // One bounded, real input retry is permitted only when the
                // original screen is demonstrably unchanged. Never bypass a
                // navigation success or the destination's actual UI actions.
                XCTAssertTrue(rootStatus.exists && editorRow.isHittable,
                              "Editor failed to appear and the original row is no longer reachable")
                print("LOCAL_TEST_EDITOR: original navigation row remained visible after tap; tapping its disclosure once")
                editorRow.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
                XCTAssertTrue(enabled.waitForExistence(timeout: 5), "Test stream editor must open through its navigation row")
            }
        }
        openEditor(rootStatus: editor.staticTexts["No local test stream"])
        enabled.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.staticTexts["local-fixture-name"].waitForExistence(timeout: 5))
        XCTAssertEqual(editor.staticTexts["local-fixture-name"].label, "Local test · Test channel")
        openEditor(rootStatus: editor.staticTexts["local-fixture-name"])
        let remove = editor.buttons["Remove local test stream"]
        for _ in 0..<5 {
            if remove.isHittable { break }
            editor.swipeUp()
        }
        XCTAssertTrue(remove.isHittable); remove.tap()
        XCTAssertTrue(editor.staticTexts["No local test stream"].waitForExistence(timeout: 5))
        editor.terminate()
        print("LOCAL_TEST_EDITOR PASS: development create, followed-entry projection and removal")
        // Preview acceptance is checked both before and after Watch handoff.
        // The first path must restore the real video tap target on admission.
        let cases = [(false, false, false, false), (false, true, false, false),
                     (true, false, false, false), (true, true, false, false), (true, true, true, false),
                     (false, true, false, true), (true, true, false, true)]
        for (preview, accept, pendingWatch, thumbnailsEnabled) in cases {
            let app = XCUIApplication(); testedApp = app
            app.launchArguments = ["--marked-content"] + (preview ? ["--marked-preview"] : [])
                + (thumbnailsEnabled ? ["--marked-thumbnails-enabled"] : [])
            app.launch()
            if preview {
                let source = app.descendants(matching: .any)["Marked stream thumbnail"].firstMatch
                XCTAssertTrue(source.waitForExistence(timeout: 5)); source.press(forDuration: 1.2)
                XCTAssertTrue(app.buttons["Watch stream"].waitForExistence(timeout: 5))
            }
            let warning = app.staticTexts["This stream has been marked as containing:"]
            XCTAssertTrue(warning.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Fixture content label, Second fixture label"].exists)
            let slot = app.descendants(matching: .any)["marked.video-slot"].firstMatch
            XCTAssertTrue(slot.waitForExistence(timeout: 5))
            XCTAssertEqual(slot.frame.width, preview ? 360 : app.frame.width, accuracy: 1,
                "Warning must fill the actual video canvas, not shrink to its ideal size")
            XCTAssertEqual(slot.frame.width / slot.frame.height, 16.0 / 9.0, accuracy: 0.03)
            XCTAssertTrue(slot.frame.insetBy(dx: -2, dy: -2).contains(warning.frame))
            XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=0")
            let remember = app.descendants(matching: .any)["marked.dontShowAgain"].firstMatch
            XCTAssertTrue(remember.waitForExistence(timeout: 5)); XCTAssertTrue(remember.isHittable)
            XCTAssertTrue(slot.frame.insetBy(dx: -2, dy: -2).contains(remember.frame))
            let proceed = app.buttons["Continue"]
            XCTAssertTrue(slot.frame.insetBy(dx: -2, dy: -2).contains(proceed.frame))
            XCTAssertGreaterThanOrEqual(proceed.frame.height, 28)
            let question = app.staticTexts["Do you want to continue?"]
            XCTAssertLessThan(remember.frame.minY - question.frame.maxY, 24, "Warning should have a compact message/action gap")
            let group = warning.frame.union(proceed.frame)
            XCTAssertLessThan(abs(group.midY - slot.frame.midY), 30, "The warning group should be centered in the video")
            if preview {
                XCTAssertFalse(app.buttons["quicklook.play-preview"].exists,
                    "Video Watch must not cover consent controls or appear to VoiceOver")
            }
            remember.tap()
            // The button action can complete before XCTest receives the updated accessibility snapshot.
            waitValue(remember, value: "Selected")
            XCTAssertFalse(app.staticTexts["Admitted"].exists)
            if accept {
                // Pending Watch must move the same gate into the theatre,
                // not bypass consent or create a second media request.
                if pendingWatch {
                    app.buttons["Watch stream"].tap()
                    XCTAssertTrue(app.staticTexts["Theatre"].waitForExistence(timeout: 5))
                    XCTAssertTrue(warning.exists)
                    XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=0")
                }
                app.buttons["Continue"].tap()
                if thumbnailsEnabled {
                    XCTAssertFalse(app.staticTexts["Show thumbnails for marked streams?"].exists)
                } else {
                    XCTAssertTrue(app.staticTexts["Show thumbnails for marked streams?"].waitForExistence(timeout: 5))
                    XCTAssertFalse(app.staticTexts["Admitted"].exists)
                    XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=0")
                    app.buttons["Show thumbnails"].tap()
                }
                XCTAssertTrue(app.staticTexts["Admitted"].waitForExistence(timeout: 5))
                XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=1")
                XCTAssertEqual(app.staticTexts["marked.preferences"].label, "warnings=false thumbnails=true")
                if preview && !pendingWatch {
                    let videoWatch = app.buttons["quicklook.play-preview"]
                    XCTAssertTrue(videoWatch.waitForExistence(timeout: 5)); XCTAssertTrue(videoWatch.isHittable)
                    videoWatch.tap()
                    XCTAssertTrue(app.staticTexts["Theatre"].waitForExistence(timeout: 5))
                    XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=1")
                }
            } else {
                app.buttons["Close"].tap()
                XCTAssertTrue(app.staticTexts["Closed"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["Watch stream"].exists, "Close must dismiss the preview itself")
                XCTAssertEqual(app.staticTexts["marked.media-starts"].label, "starts=0")
                XCTAssertEqual(app.staticTexts["marked.preferences"].label, "warnings=true thumbnails=false")
            }
            app.terminate()
        }
        print("MARKED_CONTENT_UI PASS: inline 16:9 warning; interactive preview controls; Close dismisses owner; choices before one media start")
        print("MARKED_PENDING_WATCH PASS: same pending consent into theatre; zero starts until thumbnail choice")
    }
    private func contextApp(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(); testedApp = app
        app.launchArguments = ["--thumbnail"] + arguments; app.launch()
        wait(app.staticTexts["fixture-ready"], label: "Video ready", timeout: 30)
        return app
    }
    private func openContext(_ app: XCUIApplication) {
        let source = app.descendants(matching: .any)["preview-thumbnail"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        // Leave scheduling headroom above the production 0.45s threshold on
        // loaded simulators. One hold, no retry or accessibility activation.
        source.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Watch stream"].waitForExistence(timeout: 5))
        // press() has released the finger. The native preview must persist.
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(app.buttons["Watch stream"].exists)
        let profile = app.buttons["quicklook.profile"]
        XCTAssertTrue(profile.exists, "An unavailable profile action must remain visible")
        XCTAssertFalse(profile.isEnabled, "The profile action must be exposed as disabled when it has no handler")
        XCTAssertFalse(app.buttons["quicklook.close"].exists)
        XCTAssertFalse(app.buttons["Close preview"].exists)
    }
    func testThumbnailHoldAndTap() {
        continueAfterFailure = false
        let app = contextApp(["--check-hold-motion"])
        verifyBadgeSettings(in: app)
        let thumbnail = app.descendants(matching: .any)["preview-thumbnail"].firstMatch
        let source = thumbnail.frame
        openContext(app)
        dismissPopover(app.buttons["Watch stream"], in: app)
        wait(app.staticTexts["thumbnail-previews"], label: "Previews: 1")
        wait(app.staticTexts["hold-motion"], label: "Visible centered expansion before preview")
        wait(app.staticTexts["preview-stops"], label: "Stops: 1")
        wait(app.staticTexts["source-target"], label: "Returned to source")
        wait(app.staticTexts["source-motion"], label: "Animated source")
        XCTAssertEqual(thumbnail.frame.minY, source.minY, accuracy: 1)
        XCTAssertEqual(thumbnail.frame.width, source.width, accuracy: 1)
        XCTAssertEqual(app.staticTexts["thumbnail-watches"].label, "Watches: 0", "A hold must not also watch on release")
        thumbnail.tap()
        wait(app.staticTexts["thumbnail-watches"], label: "Watches: 1")
        let drag = thumbnail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        drag.press(forDuration: 0.26, thenDragTo: drag.withOffset(CGVector(dx: 0, dy: -90)))
        XCTAssertEqual(app.staticTexts["thumbnail-previews"].label, "Previews: 1", "Scrolling must not preview")
        XCTAssertEqual(app.staticTexts["thumbnail-watches"].label, "Watches: 1", "Scrolling must not watch")
        app.terminate()
        let background = contextApp()
        openContext(background)
        XCUIDevice.shared.press(.home); background.activate()
        wait(background.staticTexts["preview-stops"], label: "Stops: 1")
        assertDismissed(background.buttons["quicklook.watch"])
        XCTAssertEqual(background.staticTexts["thumbnail-watches"].label, "Watches: 0")
        background.terminate()
        let account = contextApp(["--cancel-preview"])
        openContext(account)
        wait(account.staticTexts["preview-stops"], label: "Stops: 1", timeout: 10)
        // Stopping the player releases media ownership before the passive
        // return animation finishes. Check both outcomes independently.
        assertDismissed(account.buttons["quicklook.watch"])
        XCTAssertTrue(account.buttons["preview-thumbnail"].isHittable)
        XCTAssertEqual(account.staticTexts["preview-stops"].label, "Stops: 1")
        XCTAssertEqual(account.staticTexts["thumbnail-watches"].label, "Watches: 0")
        print("THUMBNAIL_LIFT PASS: slight centered expansion; rendered artwork outside clip; held scroll cancels without playback")
        print("THUMBNAIL_COORDINATES PASS: source lift/return; outside dismissal; hold/tap/scroll; background/account cancellation")
    }
    private func verifyBadgeSettings(in app: XCUIApplication) {
        XCTAssertTrue(app.images["verification.twitch"].waitForExistence(timeout: 5))
        let ordinary = app.descendants(matching: .any)["fixture.unverified"].firstMatch
        XCTAssertTrue(ordinary.waitForExistence(timeout: 5))
        XCTAssertEqual(ordinary.images.count, 0, "Ordinary channels must never receive a verification icon")
        for (option, identifier) in [("VERIFIEDBTW", "verification.verifiedbtw"), ("Off", ""), ("Twitch", "verification.twitch")] {
            app.buttons["General settings"].tap()
            XCTAssertFalse(app.descendants(matching: .any)["profile.accent-picker"].firstMatch.exists)
            let thirdParty = app.switches["chat.third-party-emotes"]
            XCTAssertTrue(thirdParty.waitForExistence(timeout: 5))
            if option != "Twitch" {
                let firstVisit = option == "VERIFIEDBTW"
                XCTAssertEqual(thirdParty.value as? String, firstVisit ? "1" : "0",
                    firstVisit ? "Third-party emotes are enabled by default" : "The option persists after reopening General")
                // The accessibility frame covers the whole SwiftUI row, but
                // the switch's touch target is the trailing native control.
                thirdParty.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
                let changed = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "value == %@", firstVisit ? "0" : "1"), object: thirdParty)
                XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
            } else {
                XCTAssertEqual(thirdParty.value as? String, "1", "The restored setting also persists")
            }
            let picker = app.buttons["verification.style"].firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5)); picker.tap()
            let choice = app.buttons[option].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5)); choice.tap()
            app.buttons["Done"].tap()
            if identifier.isEmpty {
                XCTAssertFalse(app.images["verification.twitch"].exists); XCTAssertFalse(app.images["verification.verifiedbtw"].exists)
            } else { XCTAssertTrue(app.images[identifier].waitForExistence(timeout: 5), "Selected bundled artwork must render") }
        }
        print("VERIFICATION_SETTINGS PASS: official artwork; custom artwork; Off; default; unverified suppression")
    }
    // Classify an actual screen pixel from AVPlayerLayer's decoded movie. A
    // static image or readyForDisplay alone cannot satisfy the changing frames.
    private func videoColor(_ point: CGPoint, in app: XCUIApplication) -> Int? {
        // One coherent bounds snapshot, not four separate accessibility-tree
        // queries per pixel. Repeated remote queries can dominate frame sampling.
        let bounds = app.frame
        guard bounds.width > 0, bounds.height > 0,
              let image = app.screenshot().image.cgImage else { return nil }
        guard let bytes = screenPixel(point, bounds: bounds, image: image) else { return nil }
        if bytes[0] > 140 && bytes[1] < 70 && bytes[2] < 70 { return 0 }
        if bytes[2] > 140 && bytes[1] < 70 && bytes[0] < 70 { return 1 }
        return nil
    }
    private func screenPixel(_ point: CGPoint, bounds: CGRect, image: CGImage) -> [UInt8]? {
        guard bounds.width > 0, bounds.height > 0, bounds.contains(point) else { return nil }
        let x = (point.x - bounds.minX) / bounds.width * CGFloat(image.width)
        let y = (point.y - bounds.minY) / bounds.height * CGFloat(image.height)
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 4)
        let valid = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return true
        }
        return valid ? bytes : nil
    }
    private func assertPreviewStatus(_ status: XCUIElement, spinner: XCUIElement, inside bounds: CGRect,
                                     file: StaticString = #filePath, line: UInt = #line) {
        // Actual clipping boundary, not the accessibility union of text glyphs.
        // Require the real bottom inset as well as full text/spinner containment.
        for element in [status, spinner] {
            XCTAssertTrue(bounds.contains(element.frame), "Status must be fully inside the rounded card", file: file, line: line)
            XCTAssertGreaterThanOrEqual(bounds.maxY - element.frame.maxY, 10,
                "Footer must retain its bottom padding", file: file, line: line)
        }
    }
    func testPreviewPanelLayoutAndActions() {
        continueAfterFailure = false
        for (long, commit) in [(false, false), (false, true), (true, false)] {
            let app = contextApp(long ? ["--long-panel"] : [])
            openContext(app)
            let boundary = app.otherElements["quicklook.bounds"].firstMatch
            let watch = app.buttons["Watch stream"]
            XCTAssertTrue(boundary.waitForExistence(timeout: 15))
            let card = boundary.otherElements["quicklook.card"].firstMatch
            let video = boundary.otherElements["fixture.preview-video"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 15))
            XCTAssertTrue(video.waitForExistence(timeout: 15))
            let status = boundary.staticTexts["Buffering…"]
            let spinner = boundary.descendants(matching: .any)["quicklook.buffering-spinner"].firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 15)); XCTAssertTrue(status.isHittable)
            XCTAssertTrue(spinner.waitForExistence(timeout: 15))
            assertPreviewStatus(status, spinner: spinner, inside: boundary.frame)
            let statusFrame = status.frame
            let frame = video.frame
            XCTAssertEqual(boundary.frame.width, frame.width, accuracy: 1)
            XCTAssertEqual(boundary.frame.height, frame.height + (long ? 220 : 150), accuracy: 1,
                "Status containment must use the actual sized, rounded UIKit card")
            XCTAssertEqual(frame.height, frame.width * 9 / 16, accuracy: 1, "Preview video must remain landscape")
            XCTAssertGreaterThan(watch.frame.minY, boundary.frame.maxY, "Separate glass action menu must be below the preview")
            XCTAssertLessThan(watch.frame.width, boundary.frame.width, "Glass action menu should be compact")
            XCTAssertGreaterThanOrEqual(boundary.frame.minY, app.frame.minY + 10)
            var colors = Set<Int>()
            for _ in 0..<36 {
                if let color = videoColor(CGPoint(x: frame.midX, y: frame.midY), in: app) { colors.insert(color) }
                if colors.count == 2 { break }
                Thread.sleep(forTimeInterval: 0.15)
            }
            XCTAssertEqual(colors.count, 2, "Real decoded video must advance in the interactive preview after releasing the hold")
            XCTAssertNil(videoColor(CGPoint(x: frame.minX + 1, y: frame.minY + 1), in: app), "The real upper-left video corner must be clipped")
            XCTAssertNil(videoColor(CGPoint(x: frame.maxX - 1, y: frame.minY + 1), in: app), "The real upper-right video corner must be clipped")
            if !long {
                XCTAssertLessThan(boundary.frame.height, frame.height + 230, "Short details must not produce a tall empty panel")
            } else {
                for _ in 0..<8 {
                    if app.staticTexts["preview-last-detail"].isHittable { break }
                    card.scrollViews.firstMatch.swipeUp()
                }
                XCTAssertTrue(app.staticTexts["preview-last-detail"].isHittable, "Full details and all tags must remain reachable")
                XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Tag19")).firstMatch.exists, "The last tag must be present after scrolling")
                XCTAssertEqual(video.frame.minY, frame.minY, accuracy: 1, "Scrolling details must not move the video")
                XCTAssertTrue(status.isHittable)
                XCTAssertEqual(status.frame.minY, statusFrame.minY, accuracy: 1, "Buffering status stays outside the scrolling details")
                assertPreviewStatus(status, spinner: spinner, inside: boundary.frame)
            }
            if commit {
                let point = CGVector(dx: (frame.midX - app.frame.minX) / app.frame.width, dy: (frame.midY - app.frame.minY) / app.frame.height)
                app.coordinate(withNormalizedOffset: point).tap()
            } else {
                XCTAssertTrue(watch.isHittable)
                // One tap in the trailing padding must reach the actual row,
                // including after the independent details scroll view moves.
                watch.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.5)).tap()
            }
            let watched = app.staticTexts["preview-watched"]
            XCTAssertTrue(watched.waitForExistence(timeout: 5), "Watch action must transfer into theatre")
            XCTAssertEqual(watched.label, "Same player: 1", "Watch must reuse the decoded preview player")
            let theatreVideo = app.descendants(matching: .any)["fixture.theatre-video"].firstMatch
            XCTAssertTrue(theatreVideo.waitForExistence(timeout: 5))
            var transferredColors = Set<Int>()
            for _ in 0..<24 {
                let frame = theatreVideo.frame
                if let color = videoColor(CGPoint(x: frame.midX, y: frame.midY), in: app) { transferredColors.insert(color) }
                if transferredColors.count == 2 { break }
                Thread.sleep(forTimeInterval: 0.15)
            }
            let decoder = app.descendants(matching: .any)["fixture.decoder-state"].firstMatch
            let decoderState = decoder.exists ? String(describing: decoder.value) : "Decoder surface is absent from the theatre hierarchy"
            print("CONTEXT_VIDEO_HANDOFF: long=\(long); videoTap=\(commit); colors=\(transferredColors.count); " + decoderState)
            XCTAssertEqual(transferredColors.count, 2,
                "The same video surface must keep decoding in theatre after reparenting: " + decoderState)
            app.buttons["Close fixture theatre"].tap()
            wait(app.staticTexts["preview-stops"], label: "Stops: 1")
            wait(app.staticTexts["thumbnail-previews"], label: "Previews: 1")
            wait(app.staticTexts["thumbnail-watches"], label: "Watches: 1")
            app.terminate()
        }
        for direction in [CGVector(dx: -115, dy: 0), CGVector(dx: 115, dy: 0), CGVector(dx: 0, dy: -115), CGVector(dx: 0, dy: 115)] {
            print("PREVIEW_SWIPE BEGIN: dx=\(direction.dx) dy=\(direction.dy)")
            let app = contextApp(); openContext(app)
            let video = app.otherElements["quicklook.bounds"].otherElements["fixture.preview-video"].firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 15))
            let start = video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(direction))
            wait(app.staticTexts["preview-stops"], label: "Stops: 1")
            assertDismissed(app.buttons["quicklook.watch"])
            XCTAssertEqual(app.staticTexts["thumbnail-watches"].label, "Watches: 0", "Swipe must cancel the video-tap action")
            XCTAssertEqual(app.staticTexts["thumbnail-previews"].label, "Previews: 1")
            app.terminate()
        }
        print("PREVIEW_SWIPES PASS: left/right/up/down dismiss once; video button never watches; details scroll retained")
        print("CONTEXT_VIDEO PASS: changing decoded frames; 16:9; real upper-corner clipping; one player into theatre")
        print("PREVIEW_PANEL PASS: source-anchored preview; scrollable full details; no X; Watch action; teardown")
    }
    func testGlassControls() { exercise(plain: false) }
    func testPlainControls() { exercise(plain: true) }
    private func wait(_ element: XCUIElement, label: String, timeout: TimeInterval = 10) {
        let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: timeout), .completed)
    }
    private func waitValue(_ element: XCUIElement, value: String) {
        let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 10), .completed)
    }
    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        // Tap within the padded hit target, outside the central glyph pixels.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.18)).tap()
    }
    private func readCopiedLink(in app: XCUIApplication) {
        let paste = app.buttons["read-clipboard"]
        // PasteButton enables asynchronously through the simulator pasteboard
        // daemon; allow multiple accessibility polls under slow host I/O.
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: paste)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 15), .completed)
        paste.tap()
        wait(app.staticTexts["copied-link"], label: "https://www.twitch.tv/fixture_channel")
    }
    private func clearCopiedLink(in app: XCUIApplication) {
        let clear = app.buttons["clear-clipboard"]
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: clear)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 15), .completed)
        clear.tap()
        wait(app.staticTexts["copied-link"], label: "Missing URL", timeout: 15)
    }
    private func exercise(plain: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        testedApp = app
        if plain { app.launchArguments = ["--plain"] }
        app.launch()
        let mute = app.buttons["player.mute"], pause = app.buttons["player.pause"]
        for _ in 0..<3 {
            clearCopiedLink(in: app)
            tap(mute); wait(mute, label: "Unmute stream")
            tap(mute); wait(mute, label: "Mute stream")
            tap(pause); wait(pause, label: "Play")
            tap(pause); wait(pause, label: "Pause")
            tap(app.buttons["player.share"])
            tap(app.buttons["player.copy"])
            readCopiedLink(in: app)
            app.buttons["resize"].tap()
        }
        clearCopiedLink(in: app)
        tap(app.buttons["player.share"])
        tap(app.buttons["player.system-share"])
        // Cold share-sheet startup can expose the Copy child text before UIKit
        // aggregates that label onto its action cell, and out-of-process
        // ShareSheet accessibility IPC can take ~9 seconds per poll. Scope the
        // actual cell by its visible child with enough settling budget for
        // multiple polls, then still tap it and verify the clipboard URL.
        let copyActivity = app.otherElements["ActivityListView"].cells
            .containing(.staticText, identifier: "Copy").firstMatch
        let systemShareAppeared = copyActivity.waitForExistence(timeout: 30)
        if !systemShareAppeared { print("SYSTEM_SHARE_SNAPSHOT\n" + app.debugDescription) }
        XCTAssertTrue(systemShareAppeared, "System activity Copy cell did not appear")
        XCTAssertTrue(copyActivity.isHittable)
        copyActivity.tap()
        let dismissedShare = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: copyActivity)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissedShare], timeout: 10), .completed)
        dismissPopover(app.buttons["player.system-share"], in: app)
        readCopiedLink(in: app)
        print("PLAYER_CLIPBOARD PASS: three fresh production Copy Link round trips and UIKit Share Copy through system Paste")
        tap(app.buttons["player.settings"])
        let glassSetting = app.switches["Liquid Glass"]
        XCTAssertTrue(glassSetting.waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Show marked stream warnings"].exists)
        let resolution = app.buttons["player.resolution"]
        guard resolution.waitForExistence(timeout: 5), resolution.isHittable else {
            XCTFail("Resolution dropdown must be visible and hittable"); return
        }
        resolution.tap()
        let choice = app.buttons["480p"].firstMatch
        guard choice.waitForExistence(timeout: 5), choice.isHittable else {
            XCTFail("Resolution menu option must be visible and hittable"); return
        }
        choice.tap()
        wait(app.staticTexts["resolution-choice"], label: "480p")
        print("PLAYER_RESOLUTION PASS: native menu selects SDK quality")
        dismissPopover(glassSetting, in: app)
        tap(app.buttons["motion-checks"])
        let renderedMotion = app.staticTexts["motion-check-result"]
        let sampled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label IN {'Passed', 'Failed'}"), object: renderedMotion)
        let samplingResult = XCTWaiter.wait(for: [sampled], timeout: 65)
        let frameDetail = renderedMotion.value as? String ?? "No frame detail"
        print("PLAYER_MOTION_CHECKS sampling_scale=5; action/reversal scale=1")
        print("PLAYER_MOTION_CHECKS RESULT: " + renderedMotion.label + ": " + frameDetail)
        XCTAssertEqual(samplingResult, .completed, "Rendered motion checks never completed: " + frameDetail)
        XCTAssertEqual(renderedMotion.label, "Passed", "Rendered motion checks failed: " + frameDetail)
        print("PLAYER_MOTION_CHECKS PASS: " + frameDetail)
        let pixels = app.staticTexts["opacity-pixel-result"]
        let pixelDetail = pixels.value as? String ?? "No pixel detail"
        print("PLAYER_OPACITY_PIXELS RESULT: " + pixels.label + ": " + pixelDetail)
        XCTAssertEqual(pixels.label, "Passed", "Rendered opacity pixels failed: " + pixelDetail)
        print("PLAYER_OPACITY_PIXELS PASS: " + pixelDetail)
        // The fixture ends with a reversed fly transition. A stale hide
        // completion must not remove its controls or swallow the next action.
        tap(mute); wait(mute, label: "Unmute stream")
        tap(mute); wait(mute, label: "Mute stream")
        let holdControls = app.switches["hold-controls"]
        XCTAssertEqual(holdControls.value as? String, "1")
        // The merged accessibility switch spans its label row. Hit the actual
        // trailing thumb, observed at x=341...404 within its 402-point row.
        holdControls.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        waitValue(holdControls, value: "0")
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: mute)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 7), .completed, "Controls did not auto-hide")
        // Empty video area, away from top/bottom bars and the central play button.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.16)).tap()
        XCTAssertTrue(mute.waitForExistence(timeout: 5), "Video tap did not reveal controls")
        // The separate auto-hide check above runs with the real four-second
        // deadline. Hold visible controls during action checks: XCTest's idle
        // waits must not race a fresh deadline between existence and touch-up.
        holdControls.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        waitValue(holdControls, value: "1")
        for style in ["horizontal", "fade", "vertical"] {
            app.buttons["next-animation"].tap()
            wait(app.staticTexts["animation-style"], label: style)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.16)).tap()
            let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: mute)
            XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.16)).tap()
            XCTAssertTrue(mute.waitForExistence(timeout: 5))
            tap(mute); wait(mute, label: "Unmute stream")
            tap(mute); wait(mute, label: "Mute stream")
        }
        XCTAssertEqual(holdControls.value as? String, "1")
        tap(app.buttons["player.close"])
        XCTAssertTrue(app.staticTexts["closed"].waitForExistence(timeout: 5))
    }
}
