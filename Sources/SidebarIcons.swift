import SwiftUI

/// The icons offered for the rows of Locations and Drives. Outlined SF Symbols like
/// the sidebar's own, all of them in macOS 15 and free to use for anything: Apple
/// allows some, such as the iPhone or the video camera, only for what they show.
enum SidebarIcons {
    struct Category: Identifiable {
        let title: String
        let symbols: [String]
        var id: String { title }

        init(_ title: String, _ symbols: String) {
            self.title = title
            self.symbols = symbols.split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }

    static let categories: [Category] = [
        Category("Files & Folders", """
            folder folder.badge.gearshape folder.badge.person.crop folder.badge.questionmark doc doc.text doc.richtext doc.on.doc
            doc.zipper note.text list.bullet.rectangle checklist tray tray.full tray.2 archivebox
            shippingbox paperclip link bookmark tag books.vertical book book.closed
            text.book.closed newspaper magazine menucard square.stack square.stack.3d.up rectangle.stack square.grid.2x2
            square.grid.3x3 trash arrow.down.circle arrow.up.circle clock clock.arrow.circlepath
            """),
        Category("Work & Study", """
            briefcase case building.2 building.columns person person.2 person.3 person.crop.circle
            person.text.rectangle graduationcap backpack pencil pencil.and.outline highlighter signature ruler
            calendar chart.bar chart.pie chart.line.uptrend.xyaxis chart.xyaxis.line function sum percent
            creditcard banknote dollarsign.circle eurosign.circle cart bag giftcard storefront
            envelope paperplane phone bubble.left bubble.left.and.bubble.right megaphone flag target
            lightbulb brain puzzlepiece
            """),
        Category("Code & Tools", """
            terminal chevron.left.forwardslash.chevron.right curlybraces number hammer wrench.and.screwdriver screwdriver wrench.adjustable
            gearshape gearshape.2 slider.horizontal.3 switch.2 ladybug ant cylinder cylinder.split.1x2
            server.rack network globe cpu memorychip testtube.2 flask atom
            key lock lock.shield shield checkmark.seal eye wand.and.stars sparkles
            app app.badge scissors magnifyingglass
            """),
        Category("Photos, Music & Video", """
            photo photo.on.rectangle photo.stack camera film movieclapper play.rectangle tv
            music.note music.note.list music.mic mic waveform headphones hifispeaker guitars
            pianokeys radio opticaldisc recordingtape paintbrush paintpalette theatermasks ticket
            gamecontroller dice
            """),
        Category("Devices & Drives", """
            desktopcomputer laptopcomputer display menubar.dock.rectangle keyboard computermouse printer scanner
            externaldrive internaldrive externaldrive.connected.to.line.below sdcard simcard cable.connector wifi antenna.radiowaves.left.and.right
            battery.100 powerplug bolt cloud
            """),
        Category("Home & Life", """
            house building bed.double sofa lamp.desk chair refrigerator washer
            fork.knife cup.and.saucer mug wineglass birthday.cake carrot gift balloon
            party.popper heart heart.text.square star pills cross.case stethoscope bandage
            figure.walk figure.run dumbbell soccerball basketball tennis.racket trophy medal
            tshirt shoe eyeglasses crown stroller umbrella teddybear
            """),
        Category("Travel & Nature", """
            airplane car bus tram bicycle sailboat ferry fuelpump
            map mappin.and.ellipse location suitcase suitcase.rolling tent mountain.2 beach.umbrella
            binoculars globe.europe.africa globe.americas globe.asia.australia sun.max moon moon.stars cloud.rain
            snowflake flame drop leaf tree camera.macro pawprint dog
            cat bird fish tortoise hare lizard
            """),
        Category("Shapes & Symbols", """
            circle square triangle diamond hexagon pentagon seal cube
            pyramid cone circle.grid.2x2 circle.grid.3x3 circle.hexagongrid square.on.circle infinity asterisk
            at exclamationmark.triangle questionmark.circle info.circle checkmark.circle plus.circle xmark.circle bell
            pin hand.thumbsup hand.raised face.smiling hourglass timer alarm stopwatch
            barcode qrcode
            """)
    ]

    static let all = Set(categories.flatMap(\.symbols))
}

/// Chooses the icon of a sidebar row. The row beside it changes at once, so the
/// picker stays open to try others.
struct SidebarIconPicker: View {
    /// The row's own icon.
    let standard: String
    /// The chosen icon; nil shows the row's own.
    @Binding var symbol: String?

    @Environment(\.locale) private var locale
    private static let cell: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { symbol = nil } label: {
                SidebarLabel("Default", symbol: standard)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                    .padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 7).fill(symbol == nil ? Theme.accentSoft : .clear))
                    .contentShape(Rectangle())
                    .hoverFill(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(symbol == nil ? .isSelected : [])
            .padding(10)

            Divider().overlay(Theme.hairline)

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: 2), count: 8), alignment: .leading, spacing: 2) {
                        ForEach(SidebarIcons.categories) { category in
                            Section {
                                ForEach(category.symbols, id: \.self) { option($0) }
                            } header: {
                                Text(L10n.ui(category.title, locale))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 10).padding(.bottom, 2).padding(.leading, 8)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 10)
                }
                .onAppear { if let symbol { scroll.scrollTo(symbol, anchor: .center) } }
            }
        }
        .frame(width: 8 * Self.cell + 7 * 2 + 20, height: 420)
        // The icons look here as they will in the sidebar, whatever lies behind the popover.
        .presentationBackground(Theme.sidebarBG)
    }

    private func option(_ name: String) -> some View {
        let selected = symbol == name
        return Button { symbol = name } label: {
            // The weight and color of the sidebar, a little larger.
            Image(systemName: name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Theme.accentText : Theme.secondary)
                .frame(width: Self.cell, height: Self.cell)
                .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.accentSoft : .clear))
                .contentShape(Rectangle())
                .hoverFill(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
