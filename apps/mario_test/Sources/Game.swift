import SwiftUI

final class Game: ObservableObject {
    let T: CGFloat = 32
    let cols = 80
    let rows = 12
    let flagX: CGFloat = 77 * 32 + 14

    struct Enemy { var x: CGFloat; var y: CGFloat; var dir: CGFloat; var alive: Bool }
    struct Coin { var x: CGFloat; var y: CGFloat; var taken: Bool }

    var grid: [[UInt8]] = []

    // Joueur
    var px: CGFloat = 64
    var py: CGFloat = 200
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    let pw: CGFloat = 22
    let ph: CGFloat = 28
    var onGround = false
    var facing: CGFloat = 1

    // Entrées tactiles
    var left = false
    var right = false
    var jumpHeld = false
    var jumpBuffer: CGFloat = 0

    // Monde
    var enemies: [Enemy] = []
    var coinList: [Coin] = []
    var coins = 0
    var won = false
    var last: Date?
    var time: CGFloat = 0

    init() {
        buildLevel()
        reset()
    }

    // MARK: Niveau

    func buildLevel() {
        var g = Array(repeating: Array(repeating: UInt8(0), count: cols), count: rows)
        let gaps: [ClosedRange<Int>] = [18...20, 37...39, 55...57]
        for c in 0..<cols {
            if gaps.contains(where: { $0.contains(c) }) { continue }
            g[10][c] = 1
            g[11][c] = 1
        }
        func put(_ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ k: UInt8) {
            for r in rs { for c in cs { g[r][c] = k } }
        }
        // Plateformes en briques
        put(7...7, 8...11, 2)
        put(7...7, 24...27, 2)
        put(6...6, 30...33, 2)
        put(8...8, 45...47, 2)
        put(7...7, 62...66, 2)
        // Tuyaux
        put(8...9, 14...15, 3)
        put(8...9, 50...51, 3)
        // Escalier final
        put(9...9, 70...70, 1)
        put(8...9, 71...71, 1)
        put(7...9, 72...72, 1)
        put(6...9, 73...73, 1)
        grid = g
    }

    func reset() {
        px = 64; py = 200; vx = 0; vy = 0
        coins = 0
        won = false
        onGround = false
        jumpBuffer = 0

        func e(_ col: Int, _ row: Int) -> Enemy {
            Enemy(x: CGFloat(col) * T + 4, y: CGFloat(row) * T - 24, dir: -1, alive: true)
        }
        enemies = [e(12, 10), e(23, 10), e(25, 7), e(33, 10), e(42, 10),
                   e(46, 8), e(48, 10), e(60, 10), e(64, 7)]

        func c(_ col: Int, _ row: Int) -> Coin {
            Coin(x: CGFloat(col) * T + 16, y: CGFloat(row) * T + 16, taken: false)
        }
        coinList = [c(9, 6), c(10, 6), c(11, 6), c(15, 7), c(19, 7), c(25, 6), c(26, 6),
                    c(31, 5), c(32, 5), c(38, 7), c(46, 7), c(51, 7), c(56, 7),
                    c(63, 6), c(64, 6), c(65, 6)]
    }

    // MARK: Physique

    func solid(_ c: Int, _ r: Int) -> Bool {
        if c < 0 || c >= cols { return true }
        if r < 0 || r >= rows { return false }
        return grid[r][c] != 0
    }

    func step(_ date: Date) {
        var dt: CGFloat = 0
        if let l = last {
            dt = CGFloat(min(max(date.timeIntervalSince(l), 0), 1.0 / 30.0))
        }
        last = date
        time += dt
        if won || dt == 0 { return }
        update(dt)
    }

    func moveX(_ dx: CGFloat) {
        px += dx
        let c0 = Int(floor(px / T)), c1 = Int(floor((px + pw - 0.01) / T))
        let r0 = Int(floor(py / T)), r1 = Int(floor((py + ph - 0.01) / T))
        for c in c0...c1 {
            for r in r0...r1 where solid(c, r) {
                if dx > 0 { px = CGFloat(c) * T - pw }
                else if dx < 0 { px = CGFloat(c + 1) * T }
                vx = 0
            }
        }
    }

    func moveY(_ dy: CGFloat) {
        py += dy
        let c0 = Int(floor(px / T)), c1 = Int(floor((px + pw - 0.01) / T))
        let r0 = Int(floor(py / T)), r1 = Int(floor((py + ph - 0.01) / T))
        for c in c0...c1 {
            for r in r0...r1 where solid(c, r) {
                if dy > 0 { py = CGFloat(r) * T - ph; onGround = true }
                else if dy < 0 { py = CGFloat(r + 1) * T }
                vy = 0
            }
        }
    }

    func update(_ dt: CGFloat) {
        // Déplacement horizontal
        let maxV: CGFloat = 180
        var target: CGFloat = 0
        if left { target -= maxV }
        if right { target += maxV }
        if target != 0 { facing = target > 0 ? 1 : -1 }
        let a: CGFloat = (target == 0 ? 1800 : 1400) * dt
        if vx < target { vx = min(vx + a, target) }
        else if vx > target { vx = max(vx - a, target) }

        // Saut
        jumpBuffer = max(0, jumpBuffer - dt)
        if jumpBuffer > 0 && onGround {
            vy = -580
            onGround = false
            jumpBuffer = 0
        }
        if !jumpHeld && vy < -230 { vy = -230 }

        vy = min(vy + 1500 * dt, 800)
        moveX(vx * dt)
        onGround = false
        moveY(vy * dt)

        if py > CGFloat(rows) * T + 64 { reset(); return }

        // Pièces
        for i in coinList.indices where !coinList[i].taken {
            let dx = coinList[i].x - (px + pw / 2)
            let dy = coinList[i].y - (py + ph / 2)
            if dx * dx + dy * dy < 22 * 22 {
                coinList[i].taken = true
                coins += 1
            }
        }

        // Ennemis
        for i in enemies.indices where enemies[i].alive {
            var e = enemies[i]
            e.x += e.dir * 45 * dt
            let frontX = e.dir > 0 ? e.x + 25 : e.x - 1
            let c = Int(floor(frontX / T))
            let midR = Int(floor((e.y + 12) / T))
            let belowR = Int(floor((e.y + 26) / T))
            if solid(c, midR) || !solid(c, belowR) {
                e.dir = -e.dir
                e.x += e.dir * 45 * dt * 2
            }
            enemies[i] = e

            if px < e.x + 24 && px + pw > e.x && py < e.y + 24 && py + ph > e.y {
                if vy > 0 && (py + ph) - e.y < 18 {
                    enemies[i].alive = false
                    vy = -380
                } else {
                    reset()
                    return
                }
            }
        }

        // Arrivée
        if px + pw > flagX { won = true }
    }

    // MARK: Rendu

    func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let s = size.height / (CGFloat(rows) * T)
        let viewW = size.width / s
        var cam = px + pw / 2 - viewW * 0.4
        cam = max(0, min(cam, CGFloat(cols) * T - viewW))

        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .color(Color(red: 0.36, green: 0.62, blue: 1.0)))
        ctx.translateBy(x: -cam * s, y: 0)
        ctx.scaleBy(x: s, y: s)

        // Nuages
        for i in 0..<9 {
            let cx = CGFloat(i) * 330 + 80
            let cy = 40 + CGFloat(i % 3) * 30
            ctx.fill(Path(ellipseIn: CGRect(x: cx, y: cy, width: 90, height: 28)),
                     with: .color(Color.white.opacity(0.9)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx + 20, y: cy - 14, width: 50, height: 28)),
                     with: .color(Color.white.opacity(0.9)))
        }

        // Tuiles visibles
        let c0 = max(0, Int(cam / T))
        let c1 = min(cols - 1, Int((cam + viewW) / T))
        if c0 <= c1 {
            for r in 0..<rows {
                for c in c0...c1 {
                    let k = grid[r][c]
                    if k == 0 { continue }
                    let rect = CGRect(x: CGFloat(c) * T, y: CGFloat(r) * T, width: T, height: T)
                    let color: Color
                    switch k {
                    case 1: color = Color(red: 0.55, green: 0.36, blue: 0.2)
                    case 2: color = Color(red: 0.8, green: 0.4, blue: 0.2)
                    default: color = Color(red: 0.1, green: 0.6, blue: 0.2)
                    }
                    ctx.fill(Path(rect), with: .color(color))
                    if k == 1 && !solid(c, r - 1) {
                        ctx.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: T, height: 7)),
                                 with: .color(Color(red: 0.3, green: 0.75, blue: 0.25)))
                    }
                    ctx.stroke(Path(rect), with: .color(Color.black.opacity(0.25)), lineWidth: 1)
                }
            }
        }

        // Drapeau
        ctx.fill(Path(CGRect(x: flagX, y: 4 * T, width: 4, height: 6 * T)),
                 with: .color(Color.gray))
        var flag = Path()
        flag.move(to: CGPoint(x: flagX + 4, y: 4 * T))
        flag.addLine(to: CGPoint(x: flagX + 32, y: 4 * T + 12))
        flag.addLine(to: CGPoint(x: flagX + 4, y: 4 * T + 24))
        flag.closeSubpath()
        ctx.fill(flag, with: .color(Color.green))

        // Pièces
        for c in coinList where !c.taken {
            let w = 14 * abs(cos(time * 4))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - w / 2, y: c.y - 8, width: max(w, 3), height: 16)),
                     with: .color(Color.yellow))
        }

        // Ennemis
        for e in enemies where e.alive {
            let body = CGRect(x: e.x, y: e.y, width: 24, height: 24)
            ctx.fill(Path(roundedRect: body, cornerRadius: 9),
                     with: .color(Color(red: 0.5, green: 0.3, blue: 0.15)))
            ctx.fill(Path(CGRect(x: e.x + 4, y: e.y + 7, width: 5, height: 6)), with: .color(Color.white))
            ctx.fill(Path(CGRect(x: e.x + 15, y: e.y + 7, width: 5, height: 6)), with: .color(Color.white))
            ctx.fill(Path(CGRect(x: e.x + 5, y: e.y + 9, width: 2, height: 3)), with: .color(Color.black))
            ctx.fill(Path(CGRect(x: e.x + 17, y: e.y + 9, width: 2, height: 3)), with: .color(Color.black))
        }

        // Joueur
        ctx.fill(Path(CGRect(x: px, y: py, width: pw, height: 9)), with: .color(Color.red))
        ctx.fill(Path(CGRect(x: px + 2, y: py + 9, width: pw - 4, height: 8)),
                 with: .color(Color(red: 1.0, green: 0.8, blue: 0.6)))
        ctx.fill(Path(CGRect(x: px, y: py + 17, width: pw, height: 11)), with: .color(Color.blue))
        let eyeX = facing > 0 ? px + 14 : px + 6
        ctx.fill(Path(CGRect(x: eyeX, y: py + 11, width: 3, height: 3)), with: .color(Color.black))
    }
}
