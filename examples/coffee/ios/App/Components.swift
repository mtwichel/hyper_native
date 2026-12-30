import SwiftUI

// Ordinary SwiftUI views. None of them knows about the server.

struct DrinkCard: View {
  let name: String
  let note: String
  let price: String
  let color: Color
  let isFavorite: Bool

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: "cup.and.saucer.fill")
        .font(.title3)
        .foregroundStyle(.white)
        .frame(width: 48, height: 48)
        .background(color.gradient, in: .rect(cornerRadius: 12))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Text(name).font(.headline)
          if isFavorite {
            Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink)
              .accessibilityLabel("Favorite")
          }
        }
        Text(note).font(.subheadline).foregroundStyle(.secondary)
      }
      Spacer(minLength: 8)
      Text(price).monospacedDigit().foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }
}

struct DrinkHero: View {
  let color: Color
  let price: String

  var body: some View {
    Image(systemName: "cup.and.saucer.fill")
      .font(.system(size: 72))
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .frame(height: 180)
      .background(color.gradient)
      .overlay(alignment: .bottomTrailing) {
        Text(price)
          .font(.headline)
          .monospacedDigit()
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(.regularMaterial, in: .capsule)
          .padding(12)
      }
      .listRowInsets(EdgeInsets())
      .accessibilityElement(children: .combine)
  }
}

/// Animates from one step to the next when the server sends a new `step`.
struct OrderProgress: View {
  let step: Int
  let label: String
  private let symbols = ["checkmark", "flame.fill", "bell.fill", "hand.thumbsup.fill"]

  var body: some View {
    VStack(spacing: 16) {
      HStack(spacing: 6) {
        ForEach(symbols.indices, id: \.self) { index in
          if index > 0 {
            Capsule()
              .fill(fill(index))
              .frame(height: 4)
          }
          Image(systemName: symbols[index])
            .font(.footnote.bold())
            .foregroundStyle(index <= step ? .white : .secondary)
            .frame(width: 34, height: 34)
            .background(fill(index), in: .circle)
            .scaleEffect(index == step ? 1.15 : 1)
        }
      }
      Text(label)
        .font(.title3.bold())
        .contentTransition(.numericText())
    }
    .padding(.vertical, 10)
    .animation(.spring(duration: 0.5), value: step)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Order status")
    .accessibilityValue(label)
  }

  // `.tint` is the theme's accent. `Color.accentColor` is only ever the asset catalog's.
  private func fill(_ index: Int) -> AnyShapeStyle {
    index <= step ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.systemFill))
  }
}

/// A custom input. Its value is submitted with the form, like a built-in one.
struct CupSizePicker: View {
  @Binding var size: String
  private let sizes = [("s", "Small", 24.0), ("m", "Medium", 32.0), ("l", "Large", 40.0)]

  var body: some View {
    HStack(spacing: 10) {
      ForEach(sizes, id: \.0) { value, label, height in
        let isSelected = size == value
        Button {
          size = value
        } label: {
          VStack(spacing: 6) {
            Image(systemName: "takeoutbag.and.cup.and.straw.fill")
              .font(.system(size: height * 0.8))
              .frame(height: 40, alignment: .bottom)
            Text(label).font(.footnote.weight(.medium))
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
          .background(
            isSelected ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .sensoryFeedback(.selection, trigger: size)
  }
}

extension Color {
  init(hex: String?) {
    let value = hex.flatMap { Int($0, radix: 16) } ?? 0x888888
    self.init(
      red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
  }
}
