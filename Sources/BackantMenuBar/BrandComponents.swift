import AppKit
import SwiftUI

struct BackantAppIconView: View {
    let size: CGFloat

    private static let cachedImage: NSImage? = BackantDataService.loadBrandImage(named: "backant-app-icon-1024.png")

    var body: some View {
        if let img = Self.cachedImage {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color.black)
                    .frame(width: size, height: size)
                Text("B")
                    .font(.system(size: size * 0.52, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
        }
    }
}

struct PillBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

func targetColor(_ kind: TargetKind) -> Color {
    switch kind {
    case .cloud: return .green
    case .staging: return .orange
    case .local: return .blue
    case .custom: return .gray
    }
}

func statusColor(_ status: TargetStatus) -> Color {
    switch status {
    case .online: return .green
    case .degraded: return .red
    case .expired: return .red
    case .offline: return .secondary
    case .unauthenticated: return .secondary.opacity(0.6)
    }
}

func statusLabel(_ status: TargetStatus) -> String {
    switch status {
    case .online: return "Online"
    case .degraded: return "API Error"
    case .expired: return "Expired"
    case .offline: return "Offline"
    case .unauthenticated: return "Signed out"
    }
}

func severityColor(_ severity: AlertSeverity) -> Color {
    switch severity {
    case .update: return .indigo
    case .warning: return .orange
    case .error: return .red
    }
}

func severityIcon(_ severity: AlertSeverity) -> String {
    switch severity {
    case .update: return "arrow.down.circle.fill"
    case .warning: return "exclamationmark.triangle.fill"
    case .error: return "exclamationmark.octagon.fill"
    }
}
