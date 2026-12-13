import SwiftUI

/// Vista previa fiel del pase tal como se verá en Apple Wallet.
struct PassCardView: View {
    let card: PassCard
    var compact = false          // true = sólo cabecera (pila de la biblioteca)
    var showBarcode = true

    private var fg: Color { Color(hex: card.foregroundHex) }
    private var lb: Color { Color(hex: card.labelHex) }
    private var bg: Color { Color(hex: card.backgroundHex) }

    var body: some View {
        if card.isDocument { documentPoster } else { standardCard }
    }

    /// Documento fotografiado: el mismo póster (artwork) que se envía a Wallet.
    private var documentPoster: some View {
        ZStack(alignment: .top) {
            if let d = card.posterPreview, let img = UIImage(data: d) {
                Image(uiImage: img).resizable().aspectRatio(PosterLayout.width / PosterLayout.height, contentMode: .fit)
            } else {
                bg.aspectRatio(PosterLayout.width / PosterLayout.height, contentMode: .fit)
                    .overlay(Image(systemName: "doc.viewfinder").font(.system(size: 50, weight: .light)).foregroundStyle(fg.opacity(0.7)))
            }
            // Sólo en la app (identifica el documento en la biblioteca); va sobre la franja de color, nunca sobre el documento.
            HStack(spacing: 8) {
                Image(systemName: card.category.symbol)
                Text(card.displayTitle).font(.headline).lineLimit(1)
                Spacer()
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 14)
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: compact ? 4 : 14, y: compact ? 2 : 8)
    }

    private var standardCard: some View {
        VStack(spacing: 0) {
            header
            if !compact {
                content
                Spacer(minLength: 12)
                if showBarcode { barcode }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: compact ? 64 : 420, alignment: .top)
        .background(background)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: compact ? 4 : 14, y: compact ? 2 : 8)
        .environment(\.colorScheme, bg.luminance > 0.6 ? .light : .dark)
    }

    private var shape: some InsettableShape { RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous) }

    @ViewBuilder private var background: some View {
        if card.style == .eventTicket, let d = card.backgroundImage, let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFill().blur(radius: 18).overlay(Color.black.opacity(0.25))
        } else if !card.gradientEndHex.isEmpty {
            LinearGradient(colors: [bg, Color(hex: card.gradientEndHex)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            bg
        }
    }

    // MARK: Cabecera: logo + texto + campos de encabezado

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            if let d = card.logoImage, let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 110, maxHeight: 34, alignment: .leading)
            } else if card.logoText.isEmpty {
                Image(systemName: card.category.symbol).font(.title3).foregroundStyle(fg)
            }
            if !card.logoText.isEmpty {
                Text(card.logoText).font(.headline).foregroundStyle(fg).lineLimit(1)
            }
            Spacer()
            ForEach(card.fields(in: .headerFields).prefix(3)) { f in
                fieldView(f, align: .trailing, valueFont: .headline)
            }
        }
        .frame(minHeight: 40)
    }

    // MARK: Cuerpo según el estilo

    @ViewBuilder private var content: some View {
        let primary = Array(card.fields(in: .primaryFields).prefix(2))
        switch card.style {
        case .boardingPass:
            HStack(alignment: .center) {
                if let a = primary.first { fieldView(a, align: .leading, valueFont: .system(size: 40, weight: .light)) }
                Spacer()
                Image(systemName: card.transit.symbol).font(.title).foregroundStyle(lb)
                Spacer()
                if primary.count > 1 { fieldView(primary[1], align: .trailing, valueFont: .system(size: 40, weight: .light)) }
            }
            .padding(.top, 18)
            row(.auxiliaryFields).padding(.top, 14)
            row(.secondaryFields).padding(.top, 10)
            footer

        case .storeCard, .coupon, .eventTicket where card.stripImage != nil:   // `where` sólo aplica a eventTicket
            ZStack(alignment: .bottomLeading) {
                strip
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(primary.prefix(1)) { f in
                        Text(f.value).font(.system(size: 40, weight: .regular)).foregroundStyle(fg).lineLimit(1).minimumScaleFactor(0.5)
                        Text(f.label.uppercased()).font(.caption).foregroundStyle(fg.opacity(0.9))
                    }
                }
                .padding(12)
            }
            .padding(.horizontal, -14)
            .padding(.top, 8)
            row(.secondaryFields, merging: .auxiliaryFields).padding(.top, 12)

        default: // generic y eventTicket con miniatura
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(primary) { f in fieldView(f, align: .leading, valueFont: .system(size: 30, weight: .regular)) }
                }
                Spacer()
                if let d = card.thumbnailImage, let img = UIImage(data: d) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 72, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.top, 18)
            row(.secondaryFields).padding(.top, 16)
            row(.auxiliaryFields).padding(.top, 10)
        }
    }

    @ViewBuilder private var strip: some View {
        if let d = card.stripImage, let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFill().frame(height: 123).frame(maxWidth: .infinity).clipped()
        } else if !card.gradientEndHex.isEmpty {
            LinearGradient(colors: [bg, Color(hex: card.gradientEndHex)], startPoint: .leading, endPoint: .trailing).frame(height: 123)
        } else {
            bg.brightness(0.06).frame(height: 123)
        }
    }

    @ViewBuilder private var footer: some View {
        if let d = card.footerImage, let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFit().frame(height: 15).padding(.top, 10)
        }
    }

    private func row(_ section: FieldSection, merging other: FieldSection? = nil) -> some View {
        var items = card.fields(in: section)
        if let other { items += card.fields(in: other) }
        let shown = Array(items.prefix(4))
        return HStack(alignment: .top) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { idx, f in
                fieldView(f, align: idx == 0 ? .leading : (idx == shown.count - 1 && shown.count > 1 ? .trailing : .leading),
                          valueFont: .body)
                if idx < shown.count - 1 { Spacer(minLength: 6) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fieldView(_ f: PassField, align: HorizontalAlignment, valueFont: Font) -> some View {
        VStack(alignment: align, spacing: 1) {
            if !f.label.isEmpty {
                Text(f.label.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(lb).lineLimit(1)
            }
            Text(f.value.isEmpty ? "—" : f.value).font(valueFont).foregroundStyle(fg).lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    // MARK: Código

    @ViewBuilder private var barcode: some View {
        if card.barcodeFormat != .none, let img = BarcodeRenderer.image(message: card.barcodeMessage.isEmpty ? "PassForge" : card.barcodeMessage,
                                                                        format: card.barcodeFormat) {
            let square = card.barcodeFormat == .qr || card.barcodeFormat == .aztec
            VStack(spacing: 4) {
                Image(uiImage: img).interpolation(.none).resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: square ? 130 : 240, height: square ? 130 : 70)
                if !card.barcodeAltText.isEmpty {
                    Text(card.barcodeAltText).font(.caption2).foregroundStyle(.black)
                }
            }
            .padding(10)
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .opacity(card.barcodeMessage.isEmpty ? 0.35 : 1)
            .padding(.bottom, 6)
        }
    }
}
