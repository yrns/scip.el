use std::path::{Path, PathBuf};

use scip::types::occurrence::Typed_range;
use scip::types::{Document, Occurrence, PositionEncoding, SymbolInformation};

pub struct ItemRow {
    pub symbol: String,
    pub roles: i32,
    pub file: String,
    pub line: i64,
    pub start_char: i64,
    pub end_char: i64,
    pub summary: String,
    pub match_length: i64,
}

pub struct SymbolRow {
    pub symbol: String,
    pub display_name: String,
    pub kind: i32,
    pub documentation: String,
    pub signature: String,
    pub enclosing_symbol: String,
}

pub struct RelationshipRow {
    pub symbol: String,
    pub target: String,
    pub is_reference: bool,
    pub is_implementation: bool,
    pub is_type_definition: bool,
    pub is_definition: bool,
}

pub struct DocumentRows {
    pub path: String,
    pub language: String,
    pub items: Vec<ItemRow>,
    pub symbols: Vec<SymbolRow>,
    pub relationships: Vec<RelationshipRow>,
    pub skipped_occurrences: usize,
}

pub fn decode_file_uri(uri: &str) -> String {
    let mut s = uri;
    if let Some(rest) = s.strip_prefix("file://") {
        s = rest;
    }
    if let Some(rest) = s.strip_prefix("localhost") {
        s = rest;
    }
    percent_decode(s)
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(h), Some(l)) = (hex_value(bytes[i + 1]), hex_value(bytes[i + 2])) {
                out.push(h * 16 + l);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_value(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

pub fn document_path(project_root: &Path, relative_path: &str) -> PathBuf {
    project_root.join(relative_path)
}

fn load_document_text(doc: &Document, project_root: &Path) -> Result<String, String> {
    if !doc.text.is_empty() {
        return Ok(doc.text.clone());
    }
    let path = document_path(project_root, &doc.relative_path);
    std::fs::read_to_string(&path).map_err(|e| format!("{}: {}", path.display(), e))
}

fn occurrence_range(occ: &Occurrence) -> Option<(i64, i64, i64, i64)> {
    if let Some(typed) = &occ.typed_range {
        let typed_range = match typed {
            Typed_range::SingleLineRange(r) => Some((
                r.line as i64,
                r.start_character as i64,
                r.line as i64,
                r.end_character as i64,
            )),
            Typed_range::MultiLineRange(r) => Some((
                r.start_line as i64,
                r.start_character as i64,
                r.end_line as i64,
                r.end_character as i64,
            )),
            _ => None,
        };
        if typed_range.is_some() {
            return typed_range;
        }
    }
    match occ.range.len() {
        4 => Some((
            occ.range[0] as i64,
            occ.range[1] as i64,
            occ.range[2] as i64,
            occ.range[3] as i64,
        )),
        3 => Some((
            occ.range[0] as i64,
            occ.range[1] as i64,
            occ.range[0] as i64,
            occ.range[2] as i64,
        )),
        _ => None,
    }
}

pub fn offset_to_char(line: &str, offset: i64, encoding: PositionEncoding) -> usize {
    let off = offset.max(0) as usize;
    match encoding {
        PositionEncoding::UTF32CodeUnitOffsetFromLineStart => off.min(line.chars().count()),
        PositionEncoding::UTF16CodeUnitOffsetFromLineStart => {
            let mut units = 0usize;
            let mut count = 0usize;
            for ch in line.chars() {
                if units >= off {
                    break;
                }
                units += ch.len_utf16();
                count += 1;
            }
            count
        }
        _ => line
            .char_indices()
            .take_while(|(i, _)| *i < off)
            .count(),
    }
}

pub fn process_document(doc: &Document, project_root: &Path) -> Result<DocumentRows, String> {
    let text = load_document_text(doc, project_root)?;
    let lines: Vec<&str> = text.split('\n').collect();
    let encoding = doc.position_encoding.enum_value_or_default();
    let mut items = Vec::with_capacity(doc.occurrences.len());
    let mut skipped_occurrences = 0usize;

    for occ in &doc.occurrences {
        let (start_line, start_col, end_line, end_col) = match occurrence_range(occ) {
            Some(r) => r,
            None => {
                skipped_occurrences += 1;
                continue;
            }
        };
        if start_line < 0
            || end_line < 0
            || start_line as usize >= lines.len()
            || end_line as usize >= lines.len()
        {
            skipped_occurrences += 1;
            continue;
        }
        let start_text = lines[start_line as usize];
        let end_text = lines[end_line as usize];
        let start_char = offset_to_char(start_text, start_col, encoding);
        let end_char = offset_to_char(end_text, end_col, encoding);
        let summary: String = if start_line == end_line {
            start_text
                .chars()
                .skip(start_char)
                .take(end_char.saturating_sub(start_char))
                .collect()
        } else {
            start_text.chars().skip(start_char).collect()
        };
        let match_length = summary.chars().count();
        items.push(ItemRow {
            symbol: occ.symbol.clone(),
            roles: occ.symbol_roles,
            file: doc.relative_path.clone(),
            line: start_line as i64 + 1,
            start_char: start_char as i64,
            end_char: (start_char + match_length) as i64,
            summary,
            match_length: match_length as i64,
        });
    }

    let mut symbols = Vec::with_capacity(doc.symbols.len());
    let mut relationships = Vec::new();
    for si in &doc.symbols {
        symbols.push(symbol_row(si));
        relationships.extend(relationship_rows(si));
    }

    Ok(DocumentRows {
        path: doc.relative_path.clone(),
        language: doc.language.clone(),
        items,
        symbols,
        relationships,
        skipped_occurrences,
    })
}

pub fn symbol_row(si: &SymbolInformation) -> SymbolRow {
    SymbolRow {
        symbol: si.symbol.clone(),
        display_name: si.display_name.clone(),
        kind: si.kind.value(),
        documentation: si.documentation.join("\n"),
        signature: si
            .signature_documentation
            .as_ref()
            .map(|s| s.text.clone())
            .unwrap_or_default(),
        enclosing_symbol: si.enclosing_symbol.clone(),
    }
}

pub fn relationship_rows(si: &SymbolInformation) -> Vec<RelationshipRow> {
    si.relationships
        .iter()
        .map(|r| RelationshipRow {
            symbol: si.symbol.clone(),
            target: r.symbol.clone(),
            is_reference: r.is_reference,
            is_implementation: r.is_implementation,
            is_type_definition: r.is_type_definition,
            is_definition: r.is_definition,
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn utf8_offsets_convert_to_char_indices() {
        let line = "ab😀cd";
        assert_eq!(
            offset_to_char(line, 0, PositionEncoding::UTF8CodeUnitOffsetFromLineStart),
            0
        );
        assert_eq!(
            offset_to_char(line, 2, PositionEncoding::UTF8CodeUnitOffsetFromLineStart),
            2
        );
        assert_eq!(
            offset_to_char(line, 6, PositionEncoding::UTF8CodeUnitOffsetFromLineStart),
            3
        );
        assert_eq!(
            offset_to_char(line, 8, PositionEncoding::UTF8CodeUnitOffsetFromLineStart),
            5
        );
    }

    #[test]
    fn utf16_offsets_convert_to_char_indices() {
        let line = "ab😀cd";
        assert_eq!(
            offset_to_char(line, 2, PositionEncoding::UTF16CodeUnitOffsetFromLineStart),
            2
        );
        assert_eq!(
            offset_to_char(line, 4, PositionEncoding::UTF16CodeUnitOffsetFromLineStart),
            3
        );
        assert_eq!(
            offset_to_char(line, 6, PositionEncoding::UTF16CodeUnitOffsetFromLineStart),
            5
        );
    }

    #[test]
    fn utf32_offsets_are_char_indices() {
        let line = "ab😀cd";
        assert_eq!(
            offset_to_char(line, 3, PositionEncoding::UTF32CodeUnitOffsetFromLineStart),
            3
        );
    }

    #[test]
    fn file_uri_decoding_strips_scheme_and_percent_escapes() {
        assert_eq!(decode_file_uri("file:///home/user/project"), "/home/user/project");
        assert_eq!(
            decode_file_uri("file:///home/user/my%20project"),
            "/home/user/my project"
        );
        assert_eq!(decode_file_uri("/plain/path"), "/plain/path");
    }
}
