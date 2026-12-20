import SwiftUI

/// Publisher pages only. No filenames or other local information enter the links.
struct StudioEdition: Identifiable {
    let id: String
    let platinum: URL
    let black: URL
    let white: URL

    init(_ language: String, _ platinum: String, _ black: String, _ white: String? = nil) {
        id = language
        self.platinum = URL(string: platinum)!
        self.black = URL(string: black)!
        self.white = URL(string: white ?? black)!
    }

    static let all: [Self] = [
        .init("ja",
              "https://www.pokemon.co.jp/game/ds/platinum/",
              "https://www.pokemon.co.jp/series/bw/"),
        .init("en",
              "https://www.nintendo.com/en-gb/Games/Nintendo-DS/Pokemon-Platinum-Version-272321.html",
              "https://www.nintendo.com/en-gb/Games/Nintendo-DS/Pokemon-Black-Version-272332.html",
              "https://www.nintendo.com/en-gb/Games/Nintendo-DS/Pokemon-White-Version-272486.html"),
        .init("fr",
              "https://www.nintendo.com/fr-fr/Jeux/Nintendo-DS/Pokemon-Version-Platine-272321.html",
              "https://www.nintendo.com/fr-fr/Jeux/Nintendo-DS/Pokemon-Version-Noire-272332.html",
              "https://www.nintendo.com/fr-fr/Jeux/Nintendo-DS/Pokemon-Version-Blanche-272486.html"),
        .init("de",
              "https://www.nintendo.com/de-de/Spiele/Nintendo-DS/Pokemon-Platin-Edition-272321.html",
              "https://www.nintendo.com/de-de/Spiele/Nintendo-DS/Pokemon-Schwarze-Edition-272332.html",
              "https://www.nintendo.com/de-de/Spiele/Nintendo-DS/Pokemon-Weisse-Edition-272486.html"),
        .init("it",
              "https://www.nintendo.com/it-it/Giochi/Nintendo-DS/Pokemon-Versione-Platino-272321.html",
              "https://www.nintendo.com/it-it/Giochi/Nintendo-DS/Pokemon-Versione-Nera-272332.html",
              "https://www.nintendo.com/it-it/Giochi/Nintendo-DS/Pokemon-Versione-Bianca-272486.html"),
        .init("ko",
              "https://pokemonkorea.co.kr/game/view/5234",
              "https://pokemonkorea.co.kr/game/view/5236"),
        .init("es",
              "https://www.nintendo.com/es-es/Juegos/Nintendo-DS/Pokemon-Edicion-Platino-272321.html",
              "https://www.nintendo.com/es-es/Juegos/Nintendo-DS/Pokemon-Edicion-Negra-272332.html",
              "https://www.nintendo.com/es-es/Juegos/Nintendo-DS/Pokemon-Edicion-Blanca-272486.html"),
    ]
}

struct StudioEditionLinks: View {
    private func page(_ title: String, _ language: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 3) {
                Text(title).fontWeight(.semibold)
                Image(systemName: "arrow.up.right").font(.caption2)
            }.foregroundStyle(Color.trail)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + " in " + language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check the game title and language on Nintendo’s and Pokémon’s official pages. These pages describe the game cards and don’t offer game downloads.")
                .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 10) {
                ForEach(StudioEdition.all) { edition in
                    let name = StudioLanguage.named(edition.id).name
                    GridRow {
                        Text(name).fontWeight(.medium)
                        page("Platinum", name, edition.platinum)
                        if edition.black == edition.white {
                            page("Black and White", name, edition.black).gridCellColumns(2)
                        } else {
                            page("Black", name, edition.black)
                            page("White", name, edition.white)
                        }
                    }
                }
            }
        }
        .font(.callout)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
