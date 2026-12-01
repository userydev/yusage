import Foundation
import SQLite3

extension SQL {
    // Consecutive requests in the same civil quarter-hour, model, cause band and detail status.
    // The ordered contexts let a summary sample its curve without reading raw log rows.
    func createSpanTable() throws {
        try run("""
            CREATE TABLE request_spans(file_id INTEGER,seq INTEGER,first REAL,last REAL,model TEXT, detailed INTEGER,
                rebuild INTEGER,n INTEGER,input INTEGER,read INTEGER,write INTEGER,output INTEGER,
                low INTEGER,high INTEGER,contexts TEXT,first_key TEXT,PRIMARY KEY(file_id,seq)) WITHOUT ROWID
            """)
        try run("CREATE INDEX span_time ON request_spans(first,last)")
    }

    func rebuildSpans(_ file: Int64) throws {
        try run("DELETE FROM request_spans WHERE file_id=?", [.integer(file)])
        try writeSpans(file, predicate: "", arguments: [], preceding: 0)
        try updateBounds(file)
        try updateActiveDuration(file)
    }

    func updateBounds(_ file: Int64) throws {
        try run("""
            UPDATE sources SET request_start=(SELECT min(stamp) FROM requests WHERE file_id=?1),
                request_end=(SELECT max(stamp) FROM requests WHERE file_id=?1),
                opening_context=(SELECT CASE WHEN detailed THEN context END FROM requests WHERE file_id=?1 ORDER BY stamp,key LIMIT 1)
            WHERE id=?1
            """, [.integer(file)])
    }

    // Sequence numbers reserve a range per quarter. Its first request ordinal identifies
    // a span, so repairing a quarter never renumbers subsequent quarters.
    static let quarterStride: Int64 = 1_000_000_000

    static func spanRange(at stamp: Double) throws -> ClosedRange<Int64> {
        guard let quarter = Int64(exactly: floor(stamp / 900)) else { throw IndexError.sqlite(SQLITE_RANGE) }
        let (base, overflow) = quarter.multipliedReportingOverflow(by: quarterStride)
        let (last, endOverflow) = base.addingReportingOverflow(quarterStride - 1)
        guard !overflow, !endOverflow else { throw IndexError.sqlite(SQLITE_RANGE) }
        return base...last
    }

    private func writeSpans(_ file: Int64, predicate: String, arguments: [SQLValue], preceding: Int64) throws {
        try run("""
            INSERT INTO request_spans
            WITH bands AS (
                SELECT *,CAST(floor(stamp/900) AS INT) quarter,
                  (context>=50000)+(context>=100000)+(context>100000)+(context>=200000)+(context>200000)
                    +(context>272000)+(context>=400000)+(context>400000)+(context>=600000)+(context>\(RequestContext.maximum)) band
                FROM requests WHERE file_id=? \(predicate)
            ), boundaries AS (
                SELECT *,row_number() OVER w + \(preceding) ordinal,
                    model IS NOT lag(model) OVER w OR band IS NOT lag(band) OVER w OR rebuild IS NOT lag(rebuild) OVER w
                    OR detailed IS NOT lag(detailed) OVER w AS boundary
                FROM bands WINDOW w AS (PARTITION BY quarter ORDER BY stamp,key)
            ), numbered AS (
                SELECT *,max(CASE WHEN boundary OR (ordinal-1)%128=0 OR ordinal=\(preceding+1) THEN ordinal END)
                    OVER (PARTITION BY quarter ORDER BY stamp,key ROWS UNBOUNDED PRECEDING) AS first_ordinal FROM boundaries
            )
            SELECT file_id,CASE WHEN quarter BETWEEN 0 AND \((Int64.max - Self.quarterStride + 1) / Self.quarterStride)
                AND first_ordinal BETWEEN 1 AND \(Self.quarterStride - 1)
                THEN quarter*\(Self.quarterStride)+first_ordinal END,min(stamp),max(stamp),model,detailed,rebuild,count(*),
                sum(input),sum(read),sum(write),sum(output),min(context),max(context),group_concat(context,','),
                max(CASE WHEN ordinal=first_ordinal THEN key END)
            FROM (SELECT * FROM numbered ORDER BY quarter,first_ordinal,stamp,key) GROUP BY quarter,first_ordinal
            """, [.integer(file)] + arguments)
    }

    // Within a quarter all gaps are active. Only the two outside gaps can exceed 30 minutes.
    private func duration(around range: [SQLValue]) throws -> Double {
        var points: [Double] = []
        try run("""
            SELECT
              (SELECT last FROM request_spans WHERE file_id=?1 AND seq<?2 ORDER BY seq DESC LIMIT 1),
              (SELECT first FROM request_spans WHERE file_id=?1 AND seq BETWEEN ?2 AND ?3 ORDER BY seq LIMIT 1),
              (SELECT last FROM request_spans WHERE file_id=?1 AND seq BETWEEN ?2 AND ?3 ORDER BY seq DESC LIMIT 1),
              (SELECT first FROM request_spans WHERE file_id=?1 AND seq>?3 ORDER BY seq LIMIT 1)
            """, range) { row in
                for i: Int32 in 0..<4 where sqlite3_column_type(row,i) != SQLITE_NULL { points.append(sqlite3_column_double(row,i)) }
            }
        return zip(points, points.dropFirst()).reduce(0) { sum, pair in
            let gap = pair.1 - pair.0
            return sum + (gap <= 1800 ? gap : 0)
        }
    }

    func repairSpans(_ file: Int64, from firstChange: RequestPosition) throws {
        let bounds = try Self.spanRange(at: firstChange.stamp)
        let base = bounds.lowerBound
        let quarter = base / Self.quarterStride
        let range: [SQLValue] = [.integer(file), .integer(base), .integer(bounds.upperBound)]
        let before = try duration(around: range)
        var start = RequestPosition(stamp: Double(quarter)*900, key: "")
        var preceding: Int64 = 0
        try run("SELECT seq,first,first_key FROM request_spans WHERE file_id=? AND seq BETWEEN ? AND ? ORDER BY seq DESC LIMIT 1", range) { r in
            let tail = RequestPosition(stamp: sqlite3_column_double(r,1), key: SQL.text(r,2))
            // Keep the preceding span for a possible merge if its successor's first request changed.
            if tail < firstChange {
                preceding = sqlite3_column_int64(r,0) - base - 1
                start = tail
            }
        }
        try run("DELETE FROM request_spans WHERE file_id=? AND seq BETWEEN ? AND ?",
                [.integer(file), .integer(base + preceding + 1), range[2]])
        try writeSpans(file, predicate: "AND (stamp,key)>=(?,?) AND stamp<?",
                       arguments: [.real(start.stamp), .text(start.key), .real(Double(quarter+1)*900)], preceding: preceding)
        let delta = try duration(around: range) - before
        try run("UPDATE sources SET active_duration=active_duration+? WHERE id=?", [.real(delta), .integer(file)])
    }

    func updateActiveDuration(_ file: Int64) throws {
        // A span stays within one quarter-hour. Its internal qualifying gaps telescope to last-first.
        try run("""
            UPDATE sources SET active_duration=(
                SELECT coalesce(sum((last-first) + CASE WHEN gap<=1800 THEN gap ELSE 0 END),0)
                FROM (SELECT first,last,first-lag(last) OVER (ORDER BY seq) gap FROM request_spans WHERE file_id=?1)
            ) WHERE id=?1
            """, [.integer(file)])
    }
}
