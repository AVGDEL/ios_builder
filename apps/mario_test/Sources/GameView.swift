import SwiftUI

struct HoldButton: View {
    let systemName: String
    var onChange: (Bool) -> Void
    @State private var down = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 32, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 84, height: 84)
            .background(Circle().fill(Color.black.opacity(down ? 0.55 : 0.28)))
            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 2))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !down { down = true; onChange(true) }
                    }
                    .onEnded { _ in
                        down = false
                        onChange(false)
                    }
            )
    }
}

struct GameView: View {
    @StateObject private var game = Game()

    var body: some View {
        TimelineView(.animation) { tl in
            let _ = game.step(tl.date)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    game.draw(&ctx, size)
                }

                Text("🪙 \(game.coins)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.leading, 60)
                    .padding(.top, 14)

                VStack {
                    Spacer()
                    HStack(spacing: 18) {
                        HoldButton(systemName: "arrow.left") { game.left = $0 }
                        HoldButton(systemName: "arrow.right") { game.right = $0 }
                        Spacer()
                        HoldButton(systemName: "arrow.up") { pressed in
                            game.jumpHeld = pressed
                            if pressed { game.jumpBuffer = 0.12 }
                        }
                    }
                    .padding(.horizontal, 50)
                    .padding(.bottom, 24)
                }

                if game.won {
                    ZStack {
                        Color.black.opacity(0.5)
                        VStack(spacing: 8) {
                            Text("🏁 Niveau terminé !").font(.largeTitle.bold())
                            Text("🪙 \(game.coins) · touche pour rejouer")
                        }
                        .foregroundColor(.white)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { game.reset() }
                }
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
    }
}
