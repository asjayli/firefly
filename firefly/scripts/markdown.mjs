// Reading the Markdown tables and sections of the handoff carriers. The
// carriers are append-only Markdown written by the recorder; a table is read
// through its own header, so a column is found by name, whatever its order;
// a byte-order mark is ignored and CRLF line endings are tolerated. One
// implementation of this reading, for coverage, ledger-summary and open.

// cells <line> — the cells of one table row: split on the pipes that separate
// cells, trimmed, `\|` restored and a pair of wrapping backticks removed.
export function cells(line) {
  return line.replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/)
    .map(cell => cell.trim().replace(/\\\|/g, '|').replace(/^`([^`]*)`$/, '$1'));
}

// table <text> <heading> — the first table under the section <heading> as
// { columns, rows }, each row an object keyed by the header's column names;
// null when the section or its table is absent. The heading is matched as
// the words written, whatever regular-expression characters they hold.
const literal = heading => heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

export function table(text, heading) {
  const lines = text.replace(/^\uFEFF/, '').split(/\r?\n/);
  const start = lines.findIndex(line => new RegExp(`^##\\s+${literal(heading)}\\s*$`, 'i').test(line));
  if (start < 0) return null;
  const body = [];
  for (const line of lines.slice(start + 1)) {
    if (/^##\s/.test(line)) break;
    body.push(line);
  }
  const head = body.findIndex(line => line.startsWith('|'));
  if (head < 0) return null;
  const columns = cells(body[head]);
  const rows = [];
  for (const line of body.slice(head + 1)) {
    if (!line.trim() && rows.length) continue;
    if (!line.startsWith('|')) break;
    const cell = cells(line);
    if (cell.every(part => /^:?-+:?$/.test(part))) continue;
    rows.push(Object.fromEntries(columns.map((name, index) => [name, cell[index] ?? ''])));
  }
  return { columns, rows };
}

// tables <text> — the data rows of every table, by the section they sit in.
// A row is read through the table's own header, so a column is found by name.
export function tables(text) {
  const found = new Map();
  let section = '';
  let columns = null;
  for (const line of text.replace(/^\uFEFF/, '').split(/\r?\n/)) {
    if (/^## /.test(line)) {
      section = line.slice(3).trim();
      columns = null;
      continue;
    }
    if (!section || !line.startsWith('|')) continue;
    const row = cells(line);
    if (!columns) {
      columns = row;
      continue;
    }
    if (row.every(cell => /^:?-+:?$/.test(cell))) continue;
    if (!found.has(section)) found.set(section, []);
    found.get(section).push(Object.fromEntries(columns.map((name, index) => [name, row[index] ?? ''])));
  }
  return found;
}

// section <text> <heading> — the lines under `## <heading>`, up to the next
// section of the same level; empty when the heading is absent.
export function section(text, heading) {
  const lines = text.replace(/^\uFEFF/, '').split(/\r?\n/);
  const start = lines.indexOf(`## ${heading}`);
  if (start < 0) return [];
  const body = [];
  for (const line of lines.slice(start + 1)) {
    if (/^##\s/.test(line)) break;
    body.push(line);
  }
  return body;
}
