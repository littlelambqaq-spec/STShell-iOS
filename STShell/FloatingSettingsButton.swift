import SwiftUI
import UIKit

enum DockSide: String {
    case left, right
}

struct FloatingSettingsButton: View {
    @AppStorage("fab_dock_side") private var dockSideRaw: String = DockSide.right.rawValue
    @AppStorage("fab_normalized_y") private var normalizedY: Double = 0.72
    @AppStorage("fab_size") private var storedSize: Double = 48.0
    @AppStorage("custom_fab_image_data") private var customImageData: Data?

    var onOpenSettings: () -> Void

    @State private var isDocked: Bool = true
    @State private var isDragging: Bool = false
    @State private var dragOffset: CGSize = .zero
    @State private var autoDockWorkItem: DispatchWorkItem?

    private let activeMargin: CGFloat = 14
    private let autoDockDelay: TimeInterval = 3.0

    private var buttonSize: CGFloat {
        CGFloat(min(max(storedSize, 36.0), 68.0))
    }

    private var dockSide: DockSide {
        DockSide(rawValue: dockSideRaw) ?? .right
    }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let safeBottom = geo.safeAreaInsets.bottom
            let minY = safeTop + buttonSize / 2 + 8
            let maxY = geo.size.height - safeBottom - buttonSize / 2 - 8

            let baseY = min(max(CGFloat(normalizedY) * geo.size.height, minY), maxY)
            let baseX = targetX(screenWidth: geo.size.width)

            let currentX = isDragging ? (baseX + dragOffset.width) : baseX
            let currentY = isDragging
                ? min(max(baseY + dragOffset.height, minY), maxY)
                : baseY

            buttonContent
                .frame(width: buttonSize, height: buttonSize)
                .scaleEffect(isDragging ? 1.06 : 1.0)
                .opacity(isDocked && !isDragging ? 0.78 : 1.0)
                .position(x: currentX, y: currentY)
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            cancelAutoDock()
                            if !isDragging {
                                isDragging = true
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    isDocked = false
                                }
                            }
                            dragOffset = value.translation
                        }
                        .onEnded { value in
                            let endX = baseX + value.translation.width
                            let endY = min(max(baseY + value.translation.height, minY), maxY)

                            normalizedY = Double(endY / max(geo.size.height, 1))
                            let newSide: DockSide = endX < geo.size.width / 2 ? .left : .right
                            dockSideRaw = newSide.rawValue

                            let distToEdge = newSide == .left ? endX : (geo.size.width - endX)
                            let shouldDockImmediately = distToEdge <= 56

                            withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                                isDragging = false
                                dragOffset = .zero
                                isDocked = shouldDockImmediately
                            }

                            if !shouldDockImmediately {
                                scheduleAutoDock()
                            }
                        }
                )
                .onTapGesture {
                    handleTap()
                }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var buttonContent: some View {
        ZStack {
            if let data = customImageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: buttonSize, height: buttonSize)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                    )
            } else {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                    )
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: buttonSize * 0.38, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
        .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
    }

    private func targetX(screenWidth: CGFloat) -> CGFloat {
        switch (dockSide, isDocked) {
        case (.left, true):
            return 0
        case (.left, false):
            return activeMargin + buttonSize / 2
        case (.right, true):
            return screenWidth
        case (.right, false):
            return screenWidth - activeMargin - buttonSize / 2
        }
    }

    private func handleTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if isDocked {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                isDocked = false
            }
            scheduleAutoDock()
        } else {
            cancelAutoDock()
            onOpenSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    isDocked = true
                }
            }
        }
    }

    private func scheduleAutoDock() {
        cancelAutoDock()
        let item = DispatchWorkItem {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                isDocked = true
            }
        }
        autoDockWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + autoDockDelay, execute: item)
    }

    private func cancelAutoDock() {
        autoDockWorkItem?.cancel()
        autoDockWorkItem = nil
    }
}
