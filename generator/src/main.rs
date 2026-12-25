mod convert;

use std::path::PathBuf;
use std::process::ExitCode;
use std::time::Instant;

use protobuf::Message;
use rusqlite::{params, Connection};
use scip::types::Index;

const SCHEMA: &str = "
CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE documents (path TEXT PRIMARY KEY, language TEXT NOT NULL);
CREATE TABLE items (
    symbol TEXT NOT NULL,
    roles INTEGER NOT NULL,
    file TEXT NOT NULL,
    line INTEGER NOT NULL,
    start_char INTEGER NOT NULL,
    end_char INTEGER NOT NULL,
    summary TEXT NOT NULL,
    match_length INTEGER NOT NULL
);
CREATE TABLE symbols (
    symbol TEXT PRIMARY KEY,
    display_name TEXT NOT NULL,
    kind INTEGER NOT NULL,
    documentation TEXT NOT NULL,
    signature TEXT NOT NULL,
    enclosing_symbol TEXT NOT NULL
);
CREATE TABLE relationships (
    symbol TEXT NOT NULL,
    target TEXT NOT NULL,
    is_reference INTEGER NOT NULL,
    is_implementation INTEGER NOT NULL,
    is_type_definition INTEGER NOT NULL,
    is_definition INTEGER NOT NULL
);
";

const INDEXES: &str = "
CREATE INDEX items_symbol ON items(symbol);
CREATE INDEX items_file ON items(file);
CREATE INDEX relationships_target ON relationships(target);
CREATE INDEX relationships_symbol ON relationships(symbol);
";

fn usage() {
    eprintln!("usage: scip-gen <index.scip> --output <db.sqlite>");
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("error: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut input: Option<String> = None;
    let mut output: Option<String> = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--output" | "-o" => {
                i += 1;
                output = Some(
                    args.get(i)
                        .ok_or("missing value for --output")?
                        .clone(),
                );
            }
            "--help" | "-h" => {
                usage();
                return Ok(());
            }
            s if s.starts_with('-') => return Err(format!("unknown option: {s}").into()),
            s => {
                if input.is_some() {
                    return Err("multiple input files given".into());
                }
                input = Some(s.to_string());
            }
        }
        i += 1;
    }
    let input = input.ok_or_else(|| {
        usage();
        "missing input .scip file".to_string()
    })?;
    let output = output.unwrap_or_else(|| "index.sqlite".to_string());

    let start = Instant::now();
    let bytes = std::fs::read(&input)?;
    let index = Index::parse_from_bytes(&bytes)?;
    eprintln!(
        "read {} ({} documents, {} external symbols)",
        input,
        index.documents.len(),
        index.external_symbols.len()
    );

    let metadata = index.metadata.as_ref();
    let project_root_uri = metadata
        .map(|m| m.project_root.clone())
        .unwrap_or_default();
    let project_root = PathBuf::from(convert::decode_file_uri(&project_root_uri));

    let mut db = Connection::open(&output)?;
    db.execute_batch(
        "PRAGMA journal_mode = MEMORY;
         PRAGMA synchronous = OFF;
         PRAGMA temp_store = MEMORY;
         PRAGMA cache_size = -64000;",
    )?;
    db.execute_batch(SCHEMA)?;

    let mut total_items = 0usize;
    let mut total_symbols = 0usize;
    let mut total_relationships = 0usize;
    let mut total_skipped = 0usize;
    let mut failures = 0usize;

    let tx = db.transaction()?;
    {
        let mut stmt_meta = tx.prepare("INSERT OR REPLACE INTO metadata (key, value) VALUES (?1, ?2)")?;
        let mut stmt_doc = tx.prepare("INSERT OR REPLACE INTO documents (path, language) VALUES (?1, ?2)")?;
        let mut stmt_item = tx.prepare(
            "INSERT INTO items (symbol, roles, file, line, start_char, end_char, summary, match_length)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
        )?;
        let mut stmt_symbol = tx.prepare(
            "INSERT OR REPLACE INTO symbols (symbol, display_name, kind, documentation, signature, enclosing_symbol)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        )?;
        let mut stmt_rel = tx.prepare(
            "INSERT INTO relationships (symbol, target, is_reference, is_implementation, is_type_definition, is_definition)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        )?;

        let mut put_meta = |key: &str, value: String| -> rusqlite::Result<()> {
            stmt_meta.execute(params![key, value])?;
            Ok(())
        };
        put_meta("project_root", project_root_uri.clone())?;
        put_meta("generator", "scip-gen".to_string())?;
        if let Some(m) = metadata {
            put_meta("tool_name", m.tool_info.as_ref().map(|t| t.name.clone()).unwrap_or_default())?;
            put_meta("tool_version", m.tool_info.as_ref().map(|t| t.version.clone()).unwrap_or_default())?;
            put_meta("protocol_version", m.version.value().to_string())?;
        }

        for doc in &index.documents {
            match convert::process_document(doc, &project_root) {
                Ok(rows) => {
                    stmt_doc.execute(params![rows.path, rows.language])?;
                    for item in &rows.items {
                        stmt_item.execute(params![
                            item.symbol,
                            item.roles,
                            item.file,
                            item.line,
                            item.start_char,
                            item.end_char,
                            item.summary,
                            item.match_length
                        ])?;
                    }
                    for symbol in &rows.symbols {
                        stmt_symbol.execute(params![
                            symbol.symbol,
                            symbol.display_name,
                            symbol.kind,
                            symbol.documentation,
                            symbol.signature,
                            symbol.enclosing_symbol
                        ])?;
                    }
                    for rel in &rows.relationships {
                        stmt_rel.execute(params![
                            rel.symbol,
                            rel.target,
                            rel.is_reference,
                            rel.is_implementation,
                            rel.is_type_definition,
                            rel.is_definition
                        ])?;
                    }
                    total_items += rows.items.len();
                    total_symbols += rows.symbols.len();
                    total_relationships += rows.relationships.len();
                    total_skipped += rows.skipped_occurrences;
                }
                Err(e) => {
                    failures += 1;
                    eprintln!("warning: {e}");
                }
            }
        }

        for si in &index.external_symbols {
            let symbol = convert::symbol_row(si);
            stmt_symbol.execute(params![
                symbol.symbol,
                symbol.display_name,
                symbol.kind,
                symbol.documentation,
                symbol.signature,
                symbol.enclosing_symbol
            ])?;
            total_symbols += 1;
            for rel in convert::relationship_rows(si) {
                stmt_rel.execute(params![
                    rel.symbol,
                    rel.target,
                    rel.is_reference,
                    rel.is_implementation,
                    rel.is_type_definition,
                    rel.is_definition
                ])?;
                total_relationships += 1;
            }
        }
    }
    tx.commit()?;
    db.execute_batch(INDEXES)?;

    eprintln!(
        "wrote {} ({} items, {} symbol infos, {} relationships, {} skipped occurrences, {} documents failed) in {:.2?}",
        output,
        total_items,
        total_symbols,
        total_relationships,
        total_skipped,
        failures,
        start.elapsed()
    );
    Ok(())
}
