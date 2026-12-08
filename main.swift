import AppKit
import QuartzCore

/// UI language, chosen from the menu and saved; defaults to the system language.
enum Language: String, CaseIterable {
    case en, vi

    var title: String { self == .en ? "English" : "Tiếng Việt" }

    private static let key = "language"
    static var current: Language = UserDefaults.standard.string(forKey: key).flatMap(Language.init)
        ?? (Locale.preferredLanguages.first?.hasPrefix("vi") == true ? .vi : .en) {
        didSet { UserDefaults.standard.set(current.rawValue, forKey: key) }
    }
}

/// Text in the current language.
func tr(_ en: String, _ vi: String) -> String { Language.current == .en ? en : vi }

enum GameMode: Int, CaseIterable {
    case classic, longTrail, advanced

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .longTrail: return "Long trail"
        case .advanced: return "Advanced"
        }
    }
}

/// Name of a hole's result by strokes relative to par (Birdie, Bogey…).
func scoreName(overPar diff: Int) -> String {
    switch diff {
    case ...(-3): return "Albatross"
    case -2: return "Eagle"
    case -1: return "Birdie"
    case 0: return "Par"
    case 1: return "Bogey"
    case 2: return "Double bogey"
    default: return "+\(diff)"
    }
}

/// Stats for one mode, persisted between launches.
struct ModeStats: Codable {
    var holes = 0
    var strokes = 0
    var par = 0                 // total par of the holes played
    var holesInOne = 0
    var best: Int?              // best result on a single hole, in strokes relative to par

    mutating func record(strokes holeStrokes: Int, par holePar: Int) {
        holes += 1
        strokes += holeStrokes
        par += holePar
        if holeStrokes == 1 { holesInOne += 1 }
        best = min(best ?? .max, holeStrokes - holePar)
    }
}

/// Each hole in Advanced mode has exactly one obstacle.
private enum Obstacle {
    /// Rock: a slow ball bounces back, a fast enough one hops over.
    case rock(x: CGFloat, width: CGFloat, height: CGFloat)
    /// Slope: a hill; the ball slows going up and rolls back if it lacks power.
    case hill(start: CGFloat, width: CGFloat, height: CGFloat)
}

/// The whole game is drawn in one view inside the menu bar status item.
/// Hold the left mouse button to set power (the power bar sweeps back and forth), release to swing.
/// Right-click (or Ctrl+click) opens the menu.
/// The course can be longer than the view; the camera follows the ball.
final class GolfView: NSView {
    private enum Phase { case aiming, charging, swinging, rolling, sinking, celebrating }

    private let ballRadius: CGFloat = 3
    private let groundY: CGFloat = 4
    private let friction: CGFloat = 140        // pt/s² deceleration while rolling
    private let maxSpeed: CGFloat = 260        // pt/s at 100% power
    private let captureSpeed: CGFloat = 80     // rolling over the hole slower than this drops it in
    private let maxBackswing: CGFloat = 1.3    // radian
    private let swingSpeed: CGFloat = 14       // radian/s
    private let powerCycle: CGFloat = 0.9      // seconds for the power bar to go 0 → 100%
    private let slopeGravity: CGFloat = 400    // slope acceleration = slopeGravity × gradient
    private let gravity: CGFloat = 600         // while the ball hops over a rock
    private let hopSpeed: CGFloat = 110        // minimum speed to hop over a rock
    private let hopLift: CGFloat = 100         // upward velocity when hopping over a rock
    private let rockBounce: CGFloat = 0.5      // fraction of speed kept when bouncing off a rock
    private let loftSpeed: CGFloat = 300       // launch speed of a lofted shot at 100% power
    private let loftGravity: CGFloat = 300     // "real" gravity of a lofted shot (height is scaled down when drawn)
    private let loftAngles: ClosedRange<CGFloat> = 15...75   // launch angle, degrees
    private let landingGrip: CGFloat = 0.7     // fraction of horizontal speed kept each time a lofted shot lands
    private let landingBounce: CGFloat = 0.3   // bounce speed = falling speed × this factor
    private let minBounceSpeed: CGFloat = 15   // bounces weaker than this ("real" units) turn into rolling
    private let angleDragSensitivity: CGFloat = 0.5          // degrees per pt of mouse drag

    /// Width of the course area (excluding the shot-type button on the right).
    static let courseWidth: CGFloat = 220
    private static let shotButtonWidth: CGFloat = 20

    var mode = GameMode.classic {
        didSet { newHole() }
    }

    private var phase = Phase.aiming
    private var courseLength: CGFloat = 0
    private var obstacle: Obstacle?
    private var holeX: CGFloat = 0
    private var ballX: CGFloat = 0
    private var ballY: CGFloat = 0             // height of the ball's bottom above the base turf
    private var velocity: CGFloat = 0          // signed: negative = to the left
    private var verticalVelocity: CGFloat = 0
    private var airborne = false
    private var flightGravity: CGFloat = 0
    private var loftSelected = false           // player chose a lofted shot
    private var hoppingRock = false            // hopping over a rock (trajectory computed to clear it)
    private var loftAngle: CGFloat = 45        // degrees, kept between shots
    private var shotStartX: CGFloat = 0
    private var direction: CGFloat = -1        // direction towards the hole
    private var clubX: CGFloat = 0
    private var clubBaseY: CGFloat = 0
    private var clubAngle: CGFloat = 0
    private var cameraX: CGFloat = 0
    private var power: CGFloat = 0
    private var powerRising = true
    private var phaseTime: CGFloat = 0
    private var message: String?
    private var messageTime: CGFloat = 0

    private(set) var strokes = 0
    private(set) var par = 0

    var onMenuRequest: (() -> Void)?
    var onHoleFinished: ((_ strokes: Int, _ par: Int) -> Void)?

    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        newHole()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Course + shot-type button on the right.
    static let totalWidth = courseWidth + shotButtonWidth

    private var shotButtonRect: NSRect {
        NSRect(x: Self.courseWidth, y: 0, width: Self.shotButtonWidth, height: bounds.height)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateToolTip()
    }

    func updateToolTip() {
        removeAllToolTips()
        addToolTip(shotButtonRect, owner: tr("Click to switch shot type: roll ↔ loft",
                                             "Bấm để đổi kiểu đánh: lăn ↔ bổng") as NSString, userData: nil)
    }

    // MARK: - Input

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onMenuRequest?(); return }
        if shotButtonRect.contains(convert(event.locationInWindow, from: nil)) {
            if phase == .aiming {
                loftSelected.toggle()
                needsDisplay = true
            }
            return
        }
        guard phase == .aiming else { return }
        phase = .charging
        power = 0
        powerRising = true
        startTimer()
    }

    override func mouseDragged(with event: NSEvent) {
        // Drag up = higher. Use deltaY (mouse movement) instead of the cursor position
        // because the menu bar sits at the top edge of the screen, so the cursor can't go higher.
        guard phase == .charging, loftSelected else { return }
        let angle = loftAngle - event.deltaY * angleDragSensitivity
        loftAngle = min(max(angle, loftAngles.lowerBound), loftAngles.upperBound)
    }

    override func mouseUp(with event: NSEvent) {
        guard phase == .charging else { return }
        phase = .swinging
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenuRequest?()
    }

    // MARK: - Course

    func newHole() {
        let viewWidth = Self.courseWidth
        switch mode {
        case .classic:
            courseLength = viewWidth
            holeX = .random(in: 16...(viewWidth * 0.45))
        case .longTrail:
            courseLength = .random(in: 520...900)
            holeX = .random(in: 16...60)
        case .advanced:
            courseLength = 260
            holeX = .random(in: 16...60)
        }
        ballX = courseLength - 28   // leave room for the backswing
        obstacle = mode == .advanced ? makeObstacle() : nil
        // Par = full-power rolls needed to reach the hole + 1 final putt, +1 if there is an obstacle.
        let rollReach = maxSpeed * maxSpeed / (2 * friction)
        par = 1 + Int((abs(ballX - holeX) / rollReach).rounded(.up)) + (obstacle == nil ? 0 : 1)
        ballY = 0
        velocity = 0
        airborne = false
        strokes = 0
        prepareShot()
        cameraX = cameraTarget
        show("Par \(par)", for: 1)
    }

    private func makeObstacle() -> Obstacle {
        if Bool.random() {
            return .rock(x: .random(in: (holeX + 40)...(ballX - 40)), width: 7, height: 6)
        }
        let width: CGFloat = 50
        return .hill(start: .random(in: (holeX + 20)...(ballX - 30 - width)), width: width, height: 7)
    }

    private func groundHeight(at x: CGFloat) -> CGFloat {
        guard case let .hill(start, width, height)? = obstacle, x > start, x < start + width else { return 0 }
        return height * (1 - cos(2 * .pi * (x - start) / width)) / 2
    }

    private func groundSlope(at x: CGFloat) -> CGFloat {
        guard case let .hill(start, width, height)? = obstacle, x > start, x < start + width else { return 0 }
        return height * .pi / width * sin(2 * .pi * (x - start) / width)
    }

    private var rockSpan: ClosedRange<CGFloat>? {
        guard case let .rock(x, width, _)? = obstacle else { return nil }
        return (x - width / 2)...(x + width / 2)
    }

    private func overlapsRock(_ x: CGFloat) -> Bool {
        rockSpan.map { x + ballRadius > $0.lowerBound && x - ballRadius < $0.upperBound } ?? false
    }

    /// Push the ball out to the rock edge it hit and bounce it back.
    private func bounceOffRock(_ rock: ClosedRange<CGFloat>) {
        ballX = velocity > 0 ? rock.lowerBound - ballRadius : rock.upperBound + ballRadius
        velocity = -velocity * rockBounce
    }

    private var cameraTarget: CGFloat {
        // Keep the ball at 3/4 of the view opposite the shot direction, leaving room to see its path.
        let target = ballX - Self.courseWidth * (0.5 - 0.25 * direction)
        return min(max(target, 0), max(0, courseLength - Self.courseWidth))
    }

    /// Lofted shot: real physics, with only the height scaled so the highest shot fits the menu bar.
    private var loftHeightScale: CGFloat {
        let maxHeight = min(12, bounds.height - groundY - ballRadius * 2 - 2)
        let highestPeak = pow(loftSpeed * sin(loftAngles.upperBound * .pi / 180), 2) / (2 * loftGravity)
        return maxHeight / highestPeak
    }

    /// Horizontal (unsigned) and vertical (scaled) velocity of a lofted shot.
    private func loftLaunch(strength: CGFloat) -> (horizontal: CGFloat, vertical: CGFloat) {
        let theta = loftAngle * .pi / 180
        let speed = strength * loftSpeed
        return (speed * cos(theta), speed * sin(theta) * loftHeightScale)
    }

    private func prepareShot() {
        phase = .aiming
        direction = holeX < ballX ? -1 : 1
        clubX = ballX - direction * (ballRadius + 4)
        clubBaseY = groundY + groundHeight(at: ballX)
        clubAngle = 0
        needsDisplay = true
    }

    private func show(_ text: String, for seconds: CGFloat) {
        message = text
        messageTime = seconds
        needsDisplay = true
        startTimer()   // so the message hides itself even while the game is idle
    }

    // MARK: - Loop

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTick, 1.0 / 20.0))
        lastTick = now
        update(dt)
        needsDisplay = true
        if phase == .aiming && message == nil && abs(cameraTarget - cameraX) < 0.5 {
            cameraX = cameraTarget
            timer?.invalidate()
            timer = nil
        }
    }

    private func update(_ dt: CGFloat) {
        if messageTime > 0 {
            messageTime -= dt
            if messageTime <= 0 { message = nil }
        }
        cameraX += (cameraTarget - cameraX) * min(1, dt * 5)

        switch phase {
        case .aiming:
            break

        case .charging:
            power += (powerRising ? 1 : -1) * dt / powerCycle
            if power >= 1 { power = 1; powerRising = false }
            if power <= 0 { power = 0; powerRising = true }
            clubAngle = power * maxBackswing

        case .swinging:
            clubAngle -= swingSpeed * dt
            if clubAngle <= 0 {
                // Club hits the ball.
                strokes += 1
                shotStartX = ballX
                let strength = max(power, 0.04)
                if loftSelected {
                    // Low angle: flies low and rolls far after landing. High angle: flies high, bounces a few times and stops near the landing spot.
                    let launch = loftLaunch(strength: strength)
                    velocity = direction * launch.horizontal
                    takeOff(lift: launch.vertical, gravity: loftGravity * loftHeightScale)
                } else {
                    velocity = direction * strength * maxSpeed
                }
                phase = .rolling
            }

        case .rolling:
            if clubAngle > -0.6 { clubAngle -= swingSpeed * dt }   // follow-through
            if airborne { fly(dt) } else { roll(dt) }

        case .sinking:
            phaseTime += dt
            if phaseTime >= 0.3 {
                onHoleFinished?(strokes, par)
                show(strokes == 1 ? "Hole in one! 🎉" : "\(scoreName(overPar: strokes - par)) · \(strokes) \(tr("strokes", "gậy"))", for: 1.8)
                phase = .celebrating
                phaseTime = 0
            }

        case .celebrating:
            phaseTime += dt
            if phaseTime >= 1.8 { newHole() }
        }
    }

    private func roll(_ dt: CGFloat) {
        let previousX = ballX
        let previousSpeed = abs(velocity)
        let slopeAccel = -slopeGravity * groundSlope(at: ballX)

        var newVelocity = velocity + slopeAccel * dt
        let speed = max(0, abs(newVelocity) - friction * dt)
        newVelocity = newVelocity < 0 ? -speed : speed
        ballX += (velocity + newVelocity) / 2 * dt
        velocity = newVelocity

        if let rock = rockSpan, overlapsRock(ballX) {
            if abs(velocity) >= hopSpeed {
                ballX = velocity > 0 ? rock.lowerBound - ballRadius : rock.upperBound + ballRadius
                velocity *= 0.85
                takeOff(lift: hopLift, gravity: gravity)
                hoppingRock = true
            } else {
                bounceOffRock(rock)
            }
        }
        ballY = groundHeight(at: ballX)

        if (previousX - holeX) * (ballX - holeX) <= 0 && previousSpeed < captureSpeed {
            sink()
            return
        }
        if leftCourse() { return }

        // Stop once velocity is gone and friction can hold the ball on the slope.
        if velocity == 0 && abs(slopeAccel) <= friction {
            if abs(ballX - holeX) < 4 { sink() } else { prepareShot() }
        }
    }

    private func takeOff(lift: CGFloat, gravity: CGFloat) {
        airborne = true
        hoppingRock = false
        verticalVelocity = lift
        flightGravity = gravity
    }

    private func fly(_ dt: CGFloat) {
        let previousX = ballX
        ballX += velocity * dt
        verticalVelocity -= flightGravity * dt
        ballY += verticalVelocity * dt
        // A lofted shot lower than the rock's top hits it and bounces back (even if one frame skips past the whole rock).
        if !hoppingRock, case let .rock(x, _, height)? = obstacle, let rock = rockSpan, ballY < height,
           overlapsRock(ballX) || (previousX - x) * (ballX - x) < 0 {
            bounceOffRock(rock)
        }
        let ground = groundHeight(at: ballX)
        if ballY <= ground && !overlapsRock(ballX) {
            ballY = ground
            // Lofted shot lands: loses some horizontal speed, bounces a few small times, then rolls on.
            // After hopping a rock it lands and keeps rolling straight away.
            let rebound = hoppingRock ? 0 : -verticalVelocity * landingBounce
            if !hoppingRock { velocity *= landingGrip }
            if rebound >= minBounceSpeed * loftHeightScale {
                verticalVelocity = rebound
            } else {
                airborne = false
                verticalVelocity = 0
            }
        }
        _ = leftCourse()
    }

    /// Ball out of bounds: 1-stroke penalty, placed back where it was hit.
    private func leftCourse() -> Bool {
        guard ballX < ballRadius || ballX > courseLength - ballRadius else { return false }
        strokes += 1
        ballX = shotStartX
        ballY = groundHeight(at: ballX)
        velocity = 0
        airborne = false
        show(tr("Out of bounds! +1 stroke", "Ra ngoài! +1 gậy"), for: 1.2)
        prepareShot()
        return true
    }

    private func sink() {
        ballX = holeX
        ballY = 0
        velocity = 0
        phase = .sinking
        phaseTime = 0
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor.labelColor
        let viewWidth = Self.courseWidth
        let height = bounds.height
        let flagHeight = min(height - groundY - 3, 16)

        drawShotButton(ink: ink)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: viewWidth, height: height)).setClip()
        let camera = NSAffineTransform()
        camera.translateX(by: -cameraX, yBy: 0)
        camera.concat()

        drawGround(from: max(2, cameraX), to: min(courseLength - 2, cameraX + viewWidth), ink: ink)

        // Rock
        if case let .rock(x, width, rockHeight)? = obstacle {
            let left = x - width / 2, right = x + width / 2
            let rock = NSBezierPath()
            rock.move(to: NSPoint(x: left, y: groundY))
            rock.line(to: NSPoint(x: left + 1, y: groundY + rockHeight * 0.7))
            rock.line(to: NSPoint(x: x - 0.5, y: groundY + rockHeight))
            rock.line(to: NSPoint(x: right - 1, y: groundY + rockHeight * 0.8))
            rock.line(to: NSPoint(x: right, y: groundY))
            rock.close()
            NSColor.systemGray.setFill()
            rock.fill()
            ink.withAlphaComponent(0.5).setStroke()
            rock.lineWidth = 0.5
            rock.stroke()
        }

        // Hole + flag
        ink.setFill()
        NSBezierPath(ovalIn: NSRect(x: holeX - 5, y: groundY - 1.5, width: 10, height: 3)).fill()
        let poleTop = groundY + flagHeight + 1
        ink.withAlphaComponent(0.7).setStroke()
        line(from: NSPoint(x: holeX, y: groundY), to: NSPoint(x: holeX, y: poleTop), width: 1)
        let flag = NSBezierPath()
        flag.move(to: NSPoint(x: holeX, y: poleTop))
        flag.line(to: NSPoint(x: holeX + 7, y: poleTop - 2.5))
        flag.line(to: NSPoint(x: holeX, y: poleTop - 5))
        flag.close()
        NSColor.systemRed.setFill()
        flag.fill()

        // Ball
        if phase != .celebrating {
            let radius = phase == .sinking ? ballRadius * max(0, 1 - phaseTime / 0.3) : ballRadius
            let centerY = groundY + ballY + ballRadius
            let ball = NSBezierPath(ovalIn: NSRect(x: ballX - radius, y: centerY - radius,
                                                   width: radius * 2, height: radius * 2))
            NSColor.white.setFill()
            ball.fill()
            ink.withAlphaComponent(0.6).setStroke()
            ball.lineWidth = 0.5
            ball.stroke()
        }

        // Golf club
        if phase != .sinking && phase != .celebrating {
            let stickLength = max(10, min(16, height - 3 - clubBaseY - 1))
            let pivot = NSPoint(x: clubX, y: clubBaseY + 1 + stickLength)
            let head = NSPoint(x: pivot.x - direction * sin(clubAngle) * stickLength,
                               y: pivot.y - cos(clubAngle) * stickLength)
            ink.setStroke()
            line(from: pivot, to: head, width: 1.2)
            line(from: head, to: NSPoint(x: head.x + direction * 3, y: head.y), width: 2.5)
        }

        // Power bar
        if phase == .charging {
            let barWidth: CGFloat = 36
            var barX = direction < 0 ? ballX - 6 - barWidth : ballX + 6
            barX = min(max(barX, cameraX + 4), cameraX + viewWidth - 4 - barWidth)
            let barRect = NSRect(x: barX, y: height - 6, width: barWidth, height: 3)
            ink.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1.5, yRadius: 1.5).fill()
            NSColor(hue: (1 - power) * 0.33, saturation: 0.9, brightness: 0.9, alpha: 1).setFill()
            var filled = barRect
            filled.size.width *= power
            if direction < 0 { filled.origin.x = barRect.maxX - filled.width }  // fills from the ball's side
            NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
            if loftSelected {
                drawAimArc(ink: ink)
                let label = NSAttributedString(string: "\(Int(loftAngle.rounded()))°", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold),
                    .foregroundColor: ink,
                ])
                let labelX = direction < 0 ? barRect.minX - label.size().width - 2 : barRect.maxX + 2
                label.draw(at: NSPoint(x: labelX, y: barRect.midY - label.size().height / 2))
            }
        }

        NSGraphicsContext.restoreGraphicsState()

        // Hole is off-screen: show direction + distance
        if holeX < cameraX || holeX > cameraX + viewWidth {
            let meters = Int((abs(holeX - ballX) / 4).rounded())
            let text = NSAttributedString(string: holeX < cameraX ? "◀ \(meters)m" : "\(meters)m ▶", attributes: [
                .font: NSFont.systemFont(ofSize: 9, weight: .medium),
                .foregroundColor: ink.withAlphaComponent(0.7),
            ])
            let x = holeX < cameraX ? 3 : viewWidth - text.size().width - 3
            text.draw(at: NSPoint(x: x, y: height - text.size().height - 1))
        }

        // Message
        if let message {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: ink,
            ]
            let text = NSAttributedString(string: message, attributes: attributes)
            let size = text.size()
            let origin = NSPoint(x: (viewWidth - size.width) / 2, y: (height - size.height) / 2)
            NSColor.windowBackgroundColor.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: NSRect(origin: origin, size: size).insetBy(dx: -5, dy: -1),
                         xRadius: 4, yRadius: 4).fill()
            text.draw(at: origin)
        }
    }

    /// Dots for the first half of the trajectory (without revealing the landing spot), for the current angle and power.
    private func drawAimArc(ink: NSColor) {
        let launch = loftLaunch(strength: max(power, 0.35))
        let gravity = loftGravity * loftHeightScale
        let apexTime = launch.vertical / gravity
        ink.withAlphaComponent(0.8).setFill()
        for step in 1...6 {
            let t = apexTime * 0.5 * CGFloat(step) / 6
            let x = ballX + direction * launch.horizontal * t
            let y = groundY + ballY + ballRadius + launch.vertical * t - gravity * t * t / 2
            NSBezierPath(ovalIn: NSRect(x: x - 1, y: y - 1, width: 2, height: 2)).fill()
        }
    }

    /// Shot-type button: straight line = roll, curve = loft.
    private func drawShotButton(ink: NSColor) {
        let rect = shotButtonRect.insetBy(dx: 2, dy: 3)
        ink.withAlphaComponent(loftSelected ? 0.28 : 0.12).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()

        let baseY = rect.minY + 4
        let left = rect.minX + 3, right = rect.maxX - 3
        ink.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.2
        path.lineCapStyle = .round
        path.move(to: NSPoint(x: right, y: baseY))
        if loftSelected {
            path.curve(to: NSPoint(x: left, y: baseY),
                       controlPoint1: NSPoint(x: right - 2, y: rect.maxY - 1),
                       controlPoint2: NSPoint(x: left + 2, y: rect.maxY - 1))
        } else {
            path.line(to: NSPoint(x: left, y: baseY))
        }
        path.stroke()
        let ball = NSBezierPath(ovalIn: NSRect(x: right - 2, y: baseY - 2, width: 4, height: 4))
        NSColor.white.setFill()
        ball.fill()
        ink.withAlphaComponent(0.6).setStroke()
        ball.lineWidth = 0.5
        ball.stroke()
    }

    private func drawGround(from start: CGFloat, to end: CGFloat, ink: NSColor) {
        let ground = NSBezierPath()
        ground.move(to: NSPoint(x: start, y: groundY + groundHeight(at: start)))
        var x = start
        while x < end {
            x = min(x + 2, end)
            ground.line(to: NSPoint(x: x, y: groundY + groundHeight(at: x)))
        }
        if case let .hill(hillStart, width, _)? = obstacle {
            // Lightly fill the hill so it stands out
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: hillStart, y: groundY))
            for step in 0...25 {
                let px = hillStart + width * CGFloat(step) / 25
                hill.line(to: NSPoint(x: px, y: groundY + groundHeight(at: px)))
            }
            hill.close()
            NSColor.systemGreen.withAlphaComponent(0.35).setFill()
            hill.fill()
        }
        ink.withAlphaComponent(0.25).setStroke()
        ground.lineWidth = 1
        ground.stroke()
    }

    private func line(from a: NSPoint, to b: NSPoint, width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: a)
        path.line(to: b)
        path.lineWidth = width
        path.lineCapStyle = .round
        path.stroke()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let modeKey = "mode"
    private var statusItem: NSStatusItem!
    private var golfView: GolfView!
    private var stats = ModeStats()      // for the current mode

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: GolfView.totalWidth)
        guard let button = statusItem.button else { return }
        golfView = GolfView(frame: NSRect(x: 0, y: 0, width: GolfView.totalWidth, height: NSStatusBar.system.thickness))
        golfView.autoresizingMask = [.width, .height]
        golfView.onMenuRequest = { [weak self] in self?.showMenu() }
        golfView.onHoleFinished = { [weak self] strokes, par in
            guard let self else { return }
            stats.record(strokes: strokes, par: par)
            saveStats()
        }
        button.addSubview(golfView)
        setMode(GameMode(rawValue: UserDefaults.standard.integer(forKey: modeKey)) ?? .classic)
    }

    // MARK: - Stats (one per mode, stored in UserDefaults)

    private func statsKey(_ mode: GameMode) -> String { "stats.\(mode.rawValue)" }

    private func setMode(_ mode: GameMode) {
        let saved = UserDefaults.standard.data(forKey: statsKey(mode))
        stats = saved.flatMap { try? JSONDecoder().decode(ModeStats.self, from: $0) } ?? ModeStats()
        golfView.mode = mode
    }

    private func saveStats() {
        guard let data = try? JSONEncoder().encode(stats) else { return }
        UserDefaults.standard.set(data, forKey: statsKey(golfView.mode))
    }

    private var statsLines: [String] {
        guard stats.holes > 0 else { return [tr("No holes completed yet", "Chưa hoàn thành lỗ nào")] }
        let average = String(format: "%.1f", Double(stats.strokes) / Double(stats.holes))
        let overPar = stats.strokes - stats.par
        let overParText = overPar > 0 ? "+\(overPar)" : overPar < 0 ? "−\(-overPar)" : "±0"
        let best = stats.best.map { " · \(tr("Best", "Tốt nhất")): \(scoreName(overPar: $0))" } ?? ""
        var lines = [tr("Played: \(stats.holes) holes · avg \(average) strokes",
                        "Đã chơi: \(stats.holes) lỗ · TB \(average) gậy"),
                     tr("Vs par: \(overParText)", "So với par: \(overParText)") + best]
        if stats.holesInOne > 0 { lines.append("Hole in one: \(stats.holesInOne)") }
        return lines
    }

    private func showMenu() {
        let menu = NSMenu()
        for title in [tr("Current hole: par \(golfView.par) · \(golfView.strokes) strokes so far",
                              "Lỗ hiện tại: par \(golfView.par) · đã đánh \(golfView.strokes) gậy")] + statsLines {
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Mode", "Chế độ"), action: nil, keyEquivalent: ""))
        for mode in GameMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.state = mode == golfView.mode ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: tr("Language", "Ngôn ngữ"), action: nil, keyEquivalent: ""))
        for (index, language) in Language.allCases.enumerated() {
            let item = NSMenuItem(title: language.title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = language == Language.current ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: tr("Tip: the right button switches roll ↔ loft; when lofting, hold + drag ↕ to adjust the angle",
                                          "Mẹo: nút bên phải đổi lăn ↔ bổng; khi đánh bổng, giữ + kéo ↕ để chỉnh góc"),
                                action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(withTitle: tr("New hole", "Lỗ mới"), action: #selector(newHole), keyEquivalent: "n").target = self
        if stats.holes > 0 {
            menu.addItem(withTitle: tr("Reset \(golfView.mode.title) stats", "Xoá thống kê \(golfView.mode.title)"), action: #selector(resetStats),
                         keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: tr("Quit", "Thoát"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let mode = GameMode(rawValue: sender.tag), mode != golfView.mode else { return }
        UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
        setMode(mode)
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        Language.current = Language.allCases[sender.tag]
        golfView.updateToolTip()
    }

    @objc private func newHole() { golfView.newHole() }

    @objc private func resetStats() {
        stats = ModeStats()
        UserDefaults.standard.removeObject(forKey: statsKey(golfView.mode))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
