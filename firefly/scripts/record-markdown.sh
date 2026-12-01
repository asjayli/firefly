#!/usr/bin/env bash

# file_mode <file> — its permission bits as a mode for chmod. GNU stat and BSD
# stat differ; probe once on a path that always exists.
file_mode() {
  if stat -c '%a' / >/dev/null 2>&1; then stat -c '%a' "$1"; else stat -f '%Lp' "$1"; fi
}

# new_file_mode — the mode a plain redirect gives a new file under this umask.
new_file_mode() {
  local mask
  mask="$(umask)"
  printf '%o' "$(( 0666 & ~(8#$mask) ))"
}

# append_row <file> <heading> <header> <row> — make sure <file> holds the
# section <heading> with a table headed <header>, creating the section or the
# header when absent, and append <row> after the section's last text line.
# Every other line is reproduced as it was, its line ending included: a
# carrier written with CRLF keeps CRLF, and its headings still match.
append_row() (
  local file="$1" heading="$2" header="$3" row="$4"
  local dir sep tmp source
  dir="$(dirname "$file")"
  mkdir -p "$dir"
  # Lock the stable directory inode: the carrier itself is about to be replaced.
  command -v flock >/dev/null || refuse "flock is required to update the carrier"
  exec 9<"$dir"
  flock -x 9 || refuse "cannot lock carrier directory: $dir"
  if [[ -L "$file" || ( -e "$file" && ! -f "$file" ) ]]; then
    refuse "carrier is not a regular file: $file"
  fi
  source="$file"
  [[ -f "$file" ]] || source=/dev/null
  sep="$(printf '%s\n' "$header" | awk -F'|' '{ out = ""; for (i = 2; i < NF; i++) out = out "---|"; print "|" out }')"
  tmp="$(mktemp "$dir/.firefly-record.XXXXXX")" || refuse "cannot write in $dir"
  trap 'rm -f -- "$tmp"' EXIT
  # The row travels by environment: `awk -v` would eat the backslashes that
  # escape pipes.
  if ! ROW_HEADING="$heading" ROW_HEADER="$header" ROW_SEP="$sep" ROW_ROW="$row" \
    awk '
      function out(line) { print line; last = line; sub(/\r$/, "", last) }
      # A line the recorder writes takes the ending of the file it joins.
      function gen(line) { out(line (crlf ? "\r" : "")) }
      # Blank lines inside a section are held back: dropped when the row ends
      # the section (they would only stack up above it), kept when text
      # follows the table.
      function blanks(   n) { n = pending; pending = 0; while (n-- > 0) gen("") }
      function close_section() {
        if (done) return
        if (need_header) { gen(""); gen(header); gen(sep) }
        gen(row)
        gen("")
        done = 1
        pending = 0
      }
      BEGIN {
        heading = ENVIRON["ROW_HEADING"]; header = ENVIRON["ROW_HEADER"]
        sep = ENVIRON["ROW_SEP"]; row = ENVIRON["ROW_ROW"]
      }
      # The first line tells the ending; a heading is then compared without
      # its trailing `\r`, so one carrier never grows a second same-named table.
      NR == 1 { crlf = ($0 ~ /\r$/) }
      {
        raw = $0
        sub(/\r$/, "")
        if (!in_section && $0 == heading) {
          in_section = 1; need_header = 1; in_table = 0
          out(raw)
          next
        }
        if (in_section && $0 ~ /^## /) {
          if (done) blanks(); else close_section()
          in_section = 0
          out(raw)
          next
        }
        if (in_section) {
          if ($0 == "") { pending++; next }
          if (need_header) {
            # Text that is not our header stays where it is; a missing table
            # is created at the end of the section, after that text.
            if ($0 == header) { need_header = 0; in_table = 1 }
            blanks()
            out(raw)
            next
          }
          if (in_table) {
            if ($0 ~ /^\|/) { blanks(); out(raw); next }
            # The first text line after the table (a hand-written note below
            # it): the row goes right after the table, the note stays below.
            gen(row)
            done = 1
            if (pending == 0) pending = 1
          }
          blanks()
          out(raw)
          next
        }
        out(raw)
      }
      END {
        if (in_section && !done) close_section()
        if (in_section) blanks()
        if (done) exit
        if (last != "") gen("")
        gen(heading)
        gen("")
        gen(header)
        gen(sep)
        gen(row)
        gen("")
      }
    ' "$source" > "$tmp"; then
    rm -f "$tmp"
    refuse "cannot update $file"
  fi
  # The replacement keeps the mode of the file it replaces, so a carrier stays
  # as readable as it was; a new carrier gets what a redirect would give it.
  if [[ -f "$file" ]]; then chmod "$(file_mode "$file")" "$tmp"; else chmod "$(new_file_mode)" "$tmp"; fi
  mv -f "$tmp" "$file"
)
