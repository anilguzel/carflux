import XCTest
import CoreLocation
@testable import Konsol

final class ParkDetectorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func fix(_ secs: TimeInterval, speed: Double = 0, speedAcc: Double = 0.5,
                     acc: Double = 5, lat: Double = 41.0) -> (CLLocation, Date) {
        let time = t0.addingTimeInterval(secs)
        let loc = CLLocation(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: 29.0),
                             altitude: 0, horizontalAccuracy: acc, verticalAccuracy: 5,
                             course: 0, courseAccuracy: 5, speed: speed, speedAccuracy: speedAcc,
                             timestamp: time)
        return (loc, time)
    }

    private func feed(_ d: inout ParkDetector, from: Int, to: Int, speed: Double = 0, acc: Double = 5) {
        for s in from...to {
            let (l, t) = fix(TimeInterval(s), speed: speed, acc: acc)
            d.ingest(l, now: t)
        }
    }

    func testBecomesStationaryOnlyAfterRequiredTime() {
        var d = ParkDetector()
        feed(&d, from: 0, to: 9)
        XCTAssertFalse(d.isStationary(now: t0.addingTimeInterval(9)))
        feed(&d, from: 10, to: 10)
        XCTAssertTrue(d.isStationary(now: t0.addingTimeInterval(10)))
    }

    func testMovementResetsImmediately() {
        var d = ParkDetector()
        feed(&d, from: 0, to: 15)
        XCTAssertTrue(d.isStationary(now: t0.addingTimeInterval(15)))
        let (l, t) = fix(16, speed: 3)
        d.ingest(l, now: t)
        XCTAssertFalse(d.isStationary(now: t))
    }

    func testStaleDataCountsAsMoving() {
        var d = ParkDetector()
        feed(&d, from: 0, to: 15)
        XCTAssertFalse(d.isStationary(now: t0.addingTimeInterval(15 + 9)))
    }

    func testPoorAccuracyCountsAsMoving() {
        var d = ParkDetector()
        feed(&d, from: 0, to: 20, acc: 200)
        XCTAssertFalse(d.isStationary(now: t0.addingTimeInterval(20)))
    }

    func testMissingSpeedWithoutHistoryCountsAsMoving() {
        var d = ParkDetector()
        let (l, t) = fix(0, speed: -1, speedAcc: -1)
        d.ingest(l, now: t)
        XCTAssertFalse(d.isStationary(now: t.addingTimeInterval(20)))
    }

    func testMissingSpeedUsesDisplacement() {
        var d = ParkDetector()
        for s in 0...12 {
            let (l, t) = fix(TimeInterval(s), speed: -1, speedAcc: -1)
            d.ingest(l, now: t)
        }
        XCTAssertTrue(d.isStationary(now: t0.addingTimeInterval(12)))

        // ~11 m/s yer değiştirme → hareket
        let (l, t) = fix(13, speed: -1, speedAcc: -1, lat: 41.0001)
        d.ingest(l, now: t)
        XCTAssertFalse(d.isStationary(now: t))
    }

    func testInvalidateResets() {
        var d = ParkDetector()
        feed(&d, from: 0, to: 15)
        d.invalidate()
        XCTAssertFalse(d.isStationary(now: t0.addingTimeInterval(15)))
    }
}

final class ParkGateTests: XCTestCase {
    func testCannotConfirmWhileMoving() {
        var g = ParkGate()
        XCTAssertFalse(g.confirm())
        XCTAssertFalse(g.videoAllowed)
    }

    func testConfirmWhenStationary() {
        var g = ParkGate()
        g.update(stationary: true)
        XCTAssertTrue(g.canConfirm)
        XCTAssertTrue(g.confirm())
        XCTAssertTrue(g.videoAllowed)
        XCTAssertFalse(g.canConfirm)
    }

    func testMovingDropsConfirmationAndRequiresAgain() {
        var g = ParkGate()
        g.update(stationary: true)
        g.confirm()
        g.update(stationary: false)
        XCTAssertFalse(g.videoAllowed)
        g.update(stationary: true)
        XCTAssertFalse(g.videoAllowed, "Tekrar durunca yeni onay gerekmeli")
        XCTAssertTrue(g.canConfirm)
    }
}


final class CalloutPlannerTests: XCTestCase {
    func testShortStepGetsOnlyNearCallout() {
        XCTAssertEqual(CalloutPlanner.plan(stepDistance: 120), [])
        XCTAssertEqual(CalloutPlanner.plan(stepDistance: 200), [100])
        XCTAssertEqual(CalloutPlanner.plan(stepDistance: 400), [300, 100])
        XCTAssertEqual(CalloutPlanner.plan(stepDistance: 5000), [1000, 300, 100])
    }

    func testCalloutsFireOnceInOrder() {
        var p = CalloutPlanner.plan(stepDistance: 5000)
        XCTAssertNil(CalloutPlanner.due(distance: 1500, pending: &p))
        XCTAssertEqual(CalloutPlanner.due(distance: 980, pending: &p), "1 kilometre sonra")
        XCTAssertNil(CalloutPlanner.due(distance: 950, pending: &p), "aynı uyarı tekrar edilmemeli")
        XCTAssertEqual(CalloutPlanner.due(distance: 290, pending: &p), "250 metre sonra")
        XCTAssertEqual(CalloutPlanner.due(distance: 99, pending: &p), "50 metre sonra")
        XCTAssertTrue(p.isEmpty)
    }

    func testSkipsMissedCalloutsWhenJumping() {
        var p = CalloutPlanner.plan(stepDistance: 5000)
        // GPS sıçraması: 1 km ve 300 m atlandı, yalnız bir uyarı söylenir.
        XCTAssertNotNil(CalloutPlanner.due(distance: 250, pending: &p))
        XCTAssertEqual(p, [100])
    }

    func testNoCalloutInsideManeuverZone() {
        var p = [100.0]
        XCTAssertNil(CalloutPlanner.due(distance: 40, pending: &p))
    }
}
