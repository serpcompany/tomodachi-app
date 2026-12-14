import SwiftUI

// MARK: - Running the checks (TOMO_SELFTEST=1, and TomoCoreTests)
//
// Every rule check is a function that reports each result to a `check` closure, `(passed, what)`. The self-test prints
// them ("ok    …" / "FAIL  …") and exits 1 on a failure; TomoCoreTests (`swift test`) turns each into an assertion.

public enum TomoCheck {
    /// Runs `checks`, printing each result; false if any failed.
    public static func run(_ checks: ((Bool, String) -> Void) -> Void) -> Bool {
        var ok = true
        checks { passed, what in
            print(line(passed, what))
            if !passed { ok = false }
        }
        return ok
    }

    /// A result as the self-test prints it.
    public static func line(_ passed: Bool, _ what: String) -> String { (passed ? "ok    " : "FAIL  ") + what }

    /// How wide `s` is on one line at `size` pt, measured by SwiftUI's own text layout: drawn at `scale`× and read to the
    /// pixel, so a width rounds up to the next 1/`scale` pt.
    @MainActor static func textWidth(_ s: String, size: CGFloat, weight: Font.Weight = .regular,
                                     design: Font.Design = .default, scale: CGFloat) -> CGFloat {
        textWidth(Text(s), size: size, weight: weight, design: design, scale: scale)
    }

    /// How wide `text` draws on one line: a view's own Text, measured as the view draws it.
    @MainActor static func textWidth(_ text: Text, size: CGFloat, weight: Font.Weight = .regular,
                                     design: Font.Design = .default, scale: CGFloat) -> CGFloat {
        let r = ImageRenderer(content: text.font(.system(size: size, weight: weight, design: design)).lineLimit(1).fixedSize())
        r.scale = scale
        return r.cgImage.map { CGFloat($0.width) / scale } ?? .infinity
    }
}
