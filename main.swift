import AppKit
import QuartzCore

/// Toàn bộ game vẽ trong một view nằm trên status item của menu bar.
/// Giữ chuột trái để canh lực (thanh lực chạy qua lại), thả ra để đánh.
/// Chuột phải (hoặc Ctrl+click) để mở menu.
final class GolfView: NSView {
    private enum Phase { case aiming, charging, swinging, rolling, sinking, celebrating }

    private let ballRadius: CGFloat = 3
    private let groundY: CGFloat = 4
    private let friction: CGFloat = 140        // pt/s² giảm tốc khi lăn
    private let maxSpeed: CGFloat = 260        // pt/s ở lực 100%
    private let captureSpeed: CGFloat = 80     // lăn qua lỗ chậm hơn mức này thì rơi vào
    private let maxBackswing: CGFloat = 1.3    // radian
    private let swingSpeed: CGFloat = 14       // radian/s
    private let powerCycle: CGFloat = 0.9      // giây để thanh lực chạy 0 → 100%

    private var phase = Phase.aiming
    private var ballX: CGFloat = 0
    private var shotStartX: CGFloat = 0
    private var velocity: CGFloat = 0
    private var holeX: CGFloat = 0
    private var direction: CGFloat = -1        // -1: đánh sang trái, 1: sang phải
    private var clubX: CGFloat = 0
    private var clubAngle: CGFloat = 0
    private var power: CGFloat = 0
    private var powerRising = true
    private var phaseTime: CGFloat = 0
    private var message: String?
    private var messageTime: CGFloat = 0

    private(set) var strokes = 0
    private(set) var holesPlayed = 0
    private(set) var totalStrokes = 0
    private(set) var holesInOne = 0

    var onMenuRequest: (() -> Void)?

    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        newHole()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Input

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onMenuRequest?(); return }
        guard phase == .aiming else { return }
        phase = .charging
        power = 0
        powerRising = true
        startTimer()
    }

    override func mouseUp(with event: NSEvent) {
        guard phase == .charging else { return }
        phase = .swinging
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenuRequest?()
    }

    // MARK: - Game state

    func newHole() {
        let width = bounds.width
        holeX = CGFloat.random(in: 16...(width * 0.45))
        ballX = width - 28   // chừa chỗ cho gậy vung ngược ra sau
        strokes = 0
        velocity = 0
        message = nil
        prepareShot()
    }

    private func prepareShot() {
        phase = .aiming
        direction = holeX < ballX ? -1 : 1
        clubX = ballX - direction * (ballRadius + 4)
        clubAngle = 0
        needsDisplay = true
    }

    private func show(_ text: String, for seconds: CGFloat) {
        message = text
        messageTime = seconds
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
        if phase == .aiming && message == nil {
            timer?.invalidate()
            timer = nil
        }
    }

    private func update(_ dt: CGFloat) {
        if messageTime > 0 {
            messageTime -= dt
            if messageTime <= 0 { message = nil }
        }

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
                // Gậy chạm bóng.
                strokes += 1
                shotStartX = ballX
                velocity = direction * max(power, 0.04) * maxSpeed
                phase = .rolling
            }

        case .rolling:
            if clubAngle > -0.6 { clubAngle -= swingSpeed * dt }   // follow-through
            roll(dt)

        case .sinking:
            phaseTime += dt
            if phaseTime >= 0.3 {
                holesPlayed += 1
                totalStrokes += strokes
                if strokes == 1 { holesInOne += 1 }
                show(strokes == 1 ? "Hole in one! 🎉" : "Vào lỗ: \(strokes) gậy", for: 1.8)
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
        let speed = abs(velocity)
        let newSpeed = max(0, speed - friction * dt)
        ballX += direction * (speed + newSpeed) / 2 * dt
        velocity = direction * newSpeed

        let crossedHole = (previousX - holeX) * (ballX - holeX) <= 0
        if crossedHole && speed < captureSpeed {
            sink()
            return
        }

        if ballX < ballRadius || ballX > bounds.width - ballRadius {
            strokes += 1
            ballX = shotStartX
            velocity = 0
            show("Ra ngoài! +1 gậy", for: 1.2)
            prepareShot()
            return
        }

        if newSpeed == 0 {
            if abs(ballX - holeX) < 4 { sink() } else { prepareShot() }
        }
    }

    private func sink() {
        ballX = holeX
        velocity = 0
        phase = .sinking
        phaseTime = 0
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor.labelColor
        let height = bounds.height
        let stickLength = min(height - groundY - 3, 16)

        // Mặt cỏ
        ink.withAlphaComponent(0.25).setStroke()
        line(from: NSPoint(x: 2, y: groundY), to: NSPoint(x: bounds.width - 2, y: groundY), width: 1)

        // Lỗ + cờ
        ink.setFill()
        NSBezierPath(ovalIn: NSRect(x: holeX - 5, y: groundY - 1.5, width: 10, height: 3)).fill()
        let poleTop = groundY + stickLength + 1
        ink.withAlphaComponent(0.7).setStroke()
        line(from: NSPoint(x: holeX, y: groundY), to: NSPoint(x: holeX, y: poleTop), width: 1)
        let flag = NSBezierPath()
        flag.move(to: NSPoint(x: holeX, y: poleTop))
        flag.line(to: NSPoint(x: holeX + 7, y: poleTop - 2.5))
        flag.line(to: NSPoint(x: holeX, y: poleTop - 5))
        flag.close()
        NSColor.systemRed.setFill()
        flag.fill()

        // Bóng
        if phase != .celebrating {
            let radius = phase == .sinking ? ballRadius * max(0, 1 - phaseTime / 0.3) : ballRadius
            let ball = NSBezierPath(ovalIn: NSRect(x: ballX - radius, y: groundY + ballRadius - radius,
                                                   width: radius * 2, height: radius * 2))
            NSColor.white.setFill()
            ball.fill()
            ink.withAlphaComponent(0.6).setStroke()
            ball.lineWidth = 0.5
            ball.stroke()
        }

        // Gậy golf
        if phase != .sinking && phase != .celebrating {
            let pivot = NSPoint(x: clubX, y: groundY + 1 + stickLength)
            let head = NSPoint(x: pivot.x - direction * sin(clubAngle) * stickLength,
                               y: pivot.y - cos(clubAngle) * stickLength)
            ink.setStroke()
            line(from: pivot, to: head, width: 1.2)
            line(from: head, to: NSPoint(x: head.x + direction * 3, y: head.y), width: 2.5)
        }

        // Thanh lực
        if phase == .charging {
            let barWidth: CGFloat = 36
            var barX = direction < 0 ? ballX - 6 - barWidth : ballX + 6
            barX = min(max(barX, 4), bounds.width - 4 - barWidth)
            let barRect = NSRect(x: barX, y: height - 6, width: barWidth, height: 3)
            ink.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1.5, yRadius: 1.5).fill()
            NSColor(hue: (1 - power) * 0.33, saturation: 0.9, brightness: 0.9, alpha: 1).setFill()
            var filled = barRect
            filled.size.width *= power
            if direction < 0 { filled.origin.x = barRect.maxX - filled.width }  // đổ ra từ phía bóng
            NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
        }

        // Thông báo
        if let message {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: ink,
            ]
            let text = NSAttributedString(string: message, attributes: attributes)
            let size = text.size()
            let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (height - size.height) / 2)
            NSColor.windowBackgroundColor.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: NSRect(origin: origin, size: size).insetBy(dx: -5, dy: -1),
                         xRadius: 4, yRadius: 4).fill()
            text.draw(at: origin)
        }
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
    private let width: CGFloat = 220
    private var statusItem: NSStatusItem!
    private var golfView: GolfView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: width)
        guard let button = statusItem.button else { return }
        golfView = GolfView(frame: NSRect(x: 0, y: 0, width: width, height: NSStatusBar.system.thickness))
        golfView.autoresizingMask = [.width, .height]
        golfView.onMenuRequest = { [weak self] in self?.showMenu() }
        button.addSubview(golfView)
    }

    private func showMenu() {
        let menu = NSMenu()
        let average = golfView.holesPlayed > 0
            ? String(format: "%.1f", Double(golfView.totalStrokes) / Double(golfView.holesPlayed))
            : "–"
        for title in ["Lỗ hiện tại: \(golfView.strokes) gậy",
                      "Đã hoàn thành: \(golfView.holesPlayed) lỗ (TB \(average) gậy)",
                      "Hole in one: \(golfView.holesInOne)"] {
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Lỗ mới", action: #selector(newHole), keyEquivalent: "n").target = self
        menu.addItem(withTitle: "Thoát", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func newHole() { golfView.newHole() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
