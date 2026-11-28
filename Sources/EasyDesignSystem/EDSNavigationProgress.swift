import SwiftUI

/// A caller-owned navigation destination. The current node is never actionable.
public struct EDSBreadcrumbItem: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String?
    public let isCurrent: Bool
    public let isEnabled: Bool
    public let action: (() -> Void)?

    public init(
        id: String,
        title: String,
        systemImage: String? = nil,
        isCurrent: Bool = false,
        isEnabled: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isCurrent = isCurrent
        self.isEnabled = isEnabled
        self.action = action
    }
}

/// Lightweight path navigation. Routing and confirmation remain the caller's responsibility.
public struct EDSBreadcrumb: View {
    @Environment(\.edsTheme) private var theme
    private let items: [EDSBreadcrumbItem]

    public init(items: [EDSBreadcrumbItem]) {
        self.items = items
    }

    public var body: some View {
        EDSFlowLayout(horizontalSpacing: theme.spacing.xs, verticalSpacing: theme.spacing.xxs) {
            ForEach(items) { item in
                HStack(spacing: theme.spacing.xs) {
                    if item.id != items.first?.id {
                        Image(systemName: "chevron.right")
                            .edsFont(.caption, tokens: theme.typography)
                            .foregroundStyle(theme.colors.textTertiary)
                            .accessibilityHidden(true)
                    }
                    if !item.isCurrent, let action = item.action {
                        Button(action: action) {
                            nodeLabel(item)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.colors.textSecondary)
                        .disabled(!item.isEnabled)
                        .opacity(item.isEnabled ? 1 : 0.5)
                    } else {
                        nodeLabel(item)
                            .foregroundStyle(item.isCurrent ? theme.colors.textPrimary : theme.colors.textSecondary)
                            .accessibilityAddTraits(item.isCurrent ? .isSelected : [])
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func nodeLabel(_ item: EDSBreadcrumbItem) -> some View {
        HStack(spacing: theme.spacing.xxs) {
            if let image = item.systemImage {
                Image(systemName: image)
                    .accessibilityHidden(true)
            }
            Text(verbatim: item.title)
        }
        .edsFont(item.isCurrent ? .bodyStrong : .body, tokens: theme.typography)
        .padding(.vertical, theme.spacing.xs)
        .contentShape(Rectangle())
    }
}

/// Full-width status text above a proportional, translucent progress fill.
/// A nil or non-finite fraction represents indeterminate progress.
public struct EDSProgressStatusBar: View {
    @Environment(\.edsTheme) private var theme
    private let message: String
    private let fractionCompleted: Double?
    private let tint: Color?
    private let fillOpacity: Double

    public init(
        _ message: String,
        fractionCompleted: Double?,
        tint: Color? = nil,
        fillOpacity: Double = 0.20
    ) {
        self.message = message
        self.fractionCompleted = fractionCompleted
        self.tint = tint
        self.fillOpacity = fillOpacity.isFinite ? min(1, max(0, fillOpacity)) : 0.20
    }

    static func normalizedFraction(_ fraction: Double?) -> Double? {
        guard let fraction, fraction.isFinite else { return nil }
        return min(1, max(0, fraction))
    }

    public var body: some View {
        let fraction = Self.normalizedFraction(fractionCompleted)
        let shape = RoundedRectangle(cornerRadius: theme.radius.sm)
        HStack(spacing: theme.spacing.xs) {
            if fraction == nil {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
            Text(verbatim: message)
                .edsFont(.body, tokens: theme.typography)
                .foregroundStyle(theme.colors.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, theme.spacing.sm)
        .padding(.vertical, theme.spacing.xs)
        .frame(maxWidth: .infinity, minHeight: theme.controlSize.buttonHeight)
        .background {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    shape.fill(theme.colors.subtleFill)
                    if let fraction {
                        Rectangle()
                            .fill((tint ?? theme.colors.primary).opacity(fillOpacity))
                            .frame(width: geometry.size.width * CGFloat(fraction))
                    }
                }
                .clipShape(shape)
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: message))
        .accessibilityValue(Text(fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? ""))
    }
}
