import Foundation

/// 使える楽器を、分類ごとの行に並べた表。画面に出す一覧と、上下左右のキーでの移動に使う。
public struct InstrumentGrid: Equatable, Sendable {
    public enum Direction: Sendable {
        case left
        case right
        case up
        case down
    }

    public struct Position: Equatable, Sendable {
        public var row: Int
        public var column: Int

        public init(row: Int, column: Int) {
            self.row = row
            self.column = column
        }
    }

    /// 1 行に並べる楽器の数。これより多い分類は、次の行へ折り返す。
    public static let columns = 8

    public let rows: [[Instrument]]

    /// 楽器はカタログの順に渡す。同じ分類の楽器は続いて並んでいる。
    public init(_ instruments: [Instrument]) {
        var rows: [[Instrument]] = []
        for instrument in instruments {
            if let last = rows.last, last[0].category == instrument.category, last.count < Self.columns {
                rows[rows.count - 1].append(instrument)
            } else {
                rows.append([instrument])
            }
        }
        self.rows = rows
    }

    public subscript(position: Position) -> Instrument { rows[position.row][position.column] }

    public func position(of id: String?) -> Position? {
        for (row, instruments) in rows.enumerated() {
            if let column = instruments.firstIndex(where: { $0.id == id }) { return Position(row: row, column: column) }
        }
        return nil
    }

    /// 隣の位置を返す。
    ///
    /// 左右は、行の端まで行くと前後の行へ続く。上下は、`column` の列にできるだけ近い楽器を選ぶ。
    /// どちらも、表の端まで行くと反対側へ回る。今の楽器が表になければ、先頭を返す。
    public func move(from id: String?, _ direction: Direction, column: Int? = nil) -> Position? {
        guard !rows.isEmpty else { return nil }
        guard let current = position(of: id) else { return Position(row: 0, column: 0) }
        switch direction {
        case .left: return step(from: current, by: -1)
        case .right: return step(from: current, by: 1)
        case .up: return jump(from: current, by: -1, column: column)
        case .down: return jump(from: current, by: 1, column: column)
        }
    }

    private func step(from current: Position, by amount: Int) -> Position? {
        let all = Array(rows.joined())
        let index = rows[..<current.row].reduce(current.column) { $0 + $1.count }
        return position(of: all[(index + amount + all.count) % all.count].id)
    }

    private func jump(from current: Position, by amount: Int, column: Int?) -> Position {
        let row = (current.row + amount + rows.count) % rows.count
        return Position(row: row, column: min(column ?? current.column, rows[row].count - 1))
    }

    /// 画面に出す行。多すぎるときは、今の行がなるべく真ん中に来る範囲だけにする。
    public func visibleRows(around row: Int, limit: Int) -> Range<Int> {
        let count = min(limit, rows.count)
        let start = min(max(0, row - count / 2), rows.count - count)
        return start..<(start + count)
    }
}
