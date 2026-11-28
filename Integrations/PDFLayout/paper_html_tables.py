"""Extract bounded, original-cell evidence from a supplementary workbook."""

import json
import sys
from zipfile import ZipFile


def preview(path):
    from openpyxl import load_workbook

    with ZipFile(path) as archive:
        entries = archive.infolist()
        if len(entries) > 1000 or sum(item.file_size for item in entries) > 64 * 1024 * 1024:
            return []
    workbook = load_workbook(path, read_only=True, data_only=True, keep_links=False)
    try:
        output = []
        for sheet in workbook.worksheets[:2]:
            rows = []
            header = False
            for cells in sheet.iter_rows(min_row=1, max_row=12, max_col=10):
                values = [cell.value for cell in cells]
                if not rows:
                    filled = [cell for cell in cells if cell.value is not None]
                    header = len(filled) > 1 and all(
                        isinstance(cell.value, str) and cell.value.strip() and cell.font.bold for cell in filled
                    )
                rows.append(["" if value is None else str(value)[:120] + ("…" if len(str(value)) > 120 else "")
                             for value in values])
            while rows and not any(rows[-1]):
                rows.pop()
            width = max((index + 1 for values in rows for index, value in enumerate(values) if value), default=0)
            if width and len(rows) >= 2:
                output.append({"sheet": sheet.title, "range": "A1:" + chr(64 + width) + str(len(rows)),
                               "rows": [values[:width] for values in rows], "column_headers": header})
        return output
    finally:
        workbook.close()


if __name__ == "__main__":
    try:
        print(json.dumps([preview(path) for path in sys.argv[1:]], ensure_ascii=False))
    except Exception:
        sys.exit(1)
