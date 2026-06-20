import SwiftUI

/// 環境音用のレコード(ビニール盤)UI。再生中はくるくる回る。
/// 中央ラベルにはピンの代表写真を入れてそれっぽく。
struct VinylRecordView: View {
    var isPlaying: Bool
    var labelImage: UIImage?
    var size: CGFloat = 88

    @State private var spin = false

    var body: some View {
        ZStack {
            // 盤面
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.18), Color(white: 0.06), .black],
                        center: .center, startRadius: 2, endRadius: size / 2
                    )
                )

            // 溝(同心円)
            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
                    .padding(CGFloat(8 + i * 7))
            }

            // 中央ラベル(代表写真 or 単色)
            Group {
                if let labelImage {
                    Image(uiImage: labelImage).resizable().scaledToFill()
                } else {
                    Circle().fill(
                        AngularGradient(colors: [.orange, .pink, .purple, .orange], center: .center)
                    )
                }
            }
            .frame(width: size * 0.42, height: size * 0.42)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))

            // 中央の穴
            Circle().fill(.black).frame(width: 6, height: 6)

            // 光沢
            Circle()
                .trim(from: 0.0, to: 0.18)
                .stroke(Color.white.opacity(0.18), lineWidth: 2)
                .padding(4)

            // 再生/停止アイコン
            Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                .font(.system(size: size * 0.16, weight: .bold))
                .foregroundStyle(.white)
                .shadow(radius: 2)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(spin ? 360 : 0))
        .animation(
            spin ? .linear(duration: 3.5).repeatForever(autoreverses: false) : .default,
            value: spin
        )
        .onChange(of: isPlaying) { _, playing in spin = playing }
        .onAppear { spin = isPlaying }
    }
}
