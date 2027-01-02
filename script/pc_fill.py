# CareTick on a PC: writes the checked marks straight into an Excel file.
# It uses the same rules as wps_fill.py; the Excel file's colour rules paint
# the cells. Link and code come from secrets.json.
#   python pc_fill.py          keep watching for new uploads
#   python pc_fill.py once     write what is waiting and stop
import json
import sys
import time
from pathlib import Path

import win32com.client

HERE = Path(__file__).resolve().parent
BOOK = Path.home() / "Desktop" / "CareTick Case Sheet.xlsx"

sys.stdout.reconfigure(encoding="utf-8")
secrets = json.loads((HERE.parent / "secrets.json").read_text(encoding="utf-8-sig"))


def workbook():
    """The case sheet: the one already open in Excel, or opens it."""
    book = win32com.client.GetObject(str(BOOK))
    book.Application.Visible = True
    book.Windows(1).Visible = True
    return book


class Values:
    def __init__(self, rows):
        self.values = self
        self.rows = rows

    def tolist(self):
        return [list(row) for row in self.rows]


def xl(cells, sheet_name):
    return Values(workbook().Worksheets(sheet_name).Range(cells).Value2)


def write_xl(data, cell, sheet_name):
    workbook().Worksheets(sheet_name).Range(cell).Value = data[0][0]


# The sheet logic is wps_fill.py without its own start-up and loop.
source = (HERE / "wps_fill.py").read_text(encoding="utf-8")
sheet = {"xl": xl, "write_xl": write_xl}
exec(source[:source.index("# Click Run once")], sheet)
sheet.update(URL=secrets["SHEET_URL"], ACCESS_CODE=secrets["ACCESS_CODE"])

fill = sheet["fill"]


def fill_and_save(entry):
    done = fill(entry)
    workbook().Save()  # saved before the upload is marked as written
    return done


sheet["fill"] = fill_and_save

workbook()
once = "once" in sys.argv[1:]
if not once:
    print("Watching for new photos. Keep this window open.")
while True:
    try:
        if not sheet["run_once"]() and once:
            print("Nothing new from CareTick.")
    except Exception as error:  # no internet, or Excel is busy: try again
        print(f"Could not check: {error}")
    if once:
        break
    time.sleep(20)
