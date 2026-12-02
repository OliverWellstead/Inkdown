import SwiftUI

struct DotGrid: View {
    var spacing: CGFloat = 26
    var dotColor: Color = Theme.dot

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var y: CGFloat = spacing
            while y < size.height {
                var x: CGFloat = spacing
                while x < size.width {
                    path.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                    x += spacing
                }
                y += spacing
            }
            context.fill(path, with: .color(dotColor.opacity(0.82)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
