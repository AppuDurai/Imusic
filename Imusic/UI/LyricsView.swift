import SwiftUI

struct LyricsView: View {
    @EnvironmentObject var player: PlaybackController

    private struct LyricRow: Identifiable {
        let index: Int
        let line: LyricLine
        var id: Int { index }
    }

    private var rows: [LyricRow] {
        lines.enumerated().map { LyricRow(index: $0.offset, line: $0.element) }
    }

    private var lines: [LyricLine] {
        guard let path = player.currentTrack?.lyricsPath,
              let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return LyricsParser.parse(raw)
    }

    private var activeIndex: Int? {
        LyricsParser.index(at: player.currentTime, in: lines)
    }

    var body: some View {
        NavigationView {
            Group {
                if lines.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "text.bubble").font(.largeTitle).foregroundColor(Theme.inactive)
                        Text("No .lrc lyrics for this track").foregroundColor(Theme.inactive)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(rows) { row in
                                    Text(row.line.text)
                                        .font(row.index == activeIndex ? .headline : .body)
                                        .foregroundColor(row.index == activeIndex ? Theme.orange : Theme.inactive)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .id(row.index)
                                }
                            }
                            .padding()
                        }
                        .onChange(of: activeIndex) { index in
                            if let index { withAnimation { proxy.scrollTo(index, anchor: .center) } }
                        }
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Lyrics")
            .navigationBarItems(trailing: Button("Done") { player.lyricsVisible = false }.foregroundColor(Theme.orange))
        }
        .navigationViewStyle(.stack)
    }
}
