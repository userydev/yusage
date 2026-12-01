import SQLite3

extension SQL {
    // Consecutive requests in the same civil quarter-hour, model, cause band and detail status.
    // The ordered contexts let a summary sample its curve without reading raw log rows.
    func createSpanTable() throws {
        try run("""
            CREATE TABLE request_spans(file_id INTEGER,seq INTEGER,first REAL,last REAL,model TEXT, detailed INTEGER,
                rebuild INTEGER,n INTEGER,input INTEGER,read INTEGER,write INTEGER,output INTEGER,
                low INTEGER,high INTEGER,contexts TEXT,PRIMARY KEY(file_id,seq)) WITHOUT ROWID
            """)
        try run("CREATE INDEX span_time ON request_spans(first,last)")
    }

    func rebuildSpans(_ file: Int64) throws {
        try run("""
            UPDATE sources SET request_start=(SELECT min(stamp) FROM requests WHERE file_id=?1),
                request_end=(SELECT max(stamp) FROM requests WHERE file_id=?1),
                opening_context=(SELECT context FROM requests WHERE file_id=?1 ORDER BY stamp,key LIMIT 1)
            WHERE id=?1
            """, [.integer(file)])
        try run("DELETE FROM request_spans WHERE file_id=?", [.integer(file)])
        try run("""
            INSERT INTO request_spans
            WITH bands AS (
                SELECT *,CAST(stamp/900 AS INT) quarter,
                  (context>=50000)+(context>=100000)+(context>100000)+(context>=200000)+(context>200000)
                    +(context>=400000)+(context>400000)+(context>=600000)+(context>\(RequestContext.maximum)) band
                FROM requests WHERE file_id=?
            ), boundaries AS (
                SELECT *,model IS NOT lag(model) OVER w OR quarter IS NOT lag(quarter) OVER w
                    OR band IS NOT lag(band) OVER w OR rebuild IS NOT lag(rebuild) OVER w
                    OR detailed IS NOT lag(detailed) OVER w AS boundary
                FROM bands WINDOW w AS (ORDER BY stamp,key)
            ), numbered AS (
                SELECT *,sum(boundary) OVER (ORDER BY stamp,key ROWS UNBOUNDED PRECEDING) seq FROM boundaries
            )
            SELECT file_id,seq,min(stamp),max(stamp),model,detailed,rebuild,count(*),sum(input),sum(read),sum(write),sum(output),
                min(context),max(context),group_concat(context,',')
            FROM (SELECT * FROM numbered ORDER BY seq,stamp,key) GROUP BY seq
            """, [.integer(file)])
        try updateActiveDuration(file)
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
