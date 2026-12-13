import SwiftCrossUI

public struct CounterView: View {
    @State private var count: Int
    private let onIncrement: @MainActor @Sendable (Int) -> Void

    public init(count: Int = 0, onIncrement: @escaping @MainActor @Sendable (Int) -> Void = { _ in }) {
        _count = State(wrappedValue: count)
        self.onIncrement = onIncrement
    }

    public var body: some View {
        VStack {
            Text("Count: \(count)")
            Button("Increment") {
                guard count < Int.max else { return }
                count += 1
                onIncrement(count)
            }
        }
    }
}
