import tempfile
import unittest
from pathlib import Path

from check import violations

BAD = """
struct Grid: View {
    @State private var offset: CGFloat = 0
    var body: some View {
        ScrollView {}
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in
                offset = y
            }
    }
}
"""

GOOD = """
private final class ScrollState { var offset: CGFloat = 0 }
struct Grid: View {
    @State private var scroll = ScrollState()
    @State private var other = 0
    var body: some View {
        ScrollView {}
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in
                scroll.offset = y
                if other == 1 {}
            }
    }
}
"""


def check(source: str) -> list[str]:
    with tempfile.TemporaryDirectory() as d:
        path = Path(d, "Grid.swift")
        path.write_text(source)
        return violations(path)


class ScrollPolicyTest(unittest.TestCase):
    def test_flags_state_written_per_scroll_frame(self):
        self.assertEqual(len(check(BAD)), 1)

    def test_allows_class_held_in_state(self):
        self.assertEqual(check(GOOD), [])


if __name__ == "__main__":
    unittest.main()
