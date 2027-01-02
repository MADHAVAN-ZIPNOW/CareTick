# CareTick: writes the checked marks into this WPS sheet. Click Run once and leave it running.
# What WPS itself provides, noted before this script adds its own names.
GIVEN = sorted(n for n in list(globals()) if not n.startswith("_"))

import datetime
import time

import requests

URL = "PASTE_YOUR_LINK_ENDING_IN_/exec"
ACCESS_CODE = "PASTE_YOUR_ACCESS_CODE"
SHEET = "PS1"

# Two different crosses, so the colour rules can tell red from blue.
MARKS = {"complete": "✓", "incomplete": "✗", "doctor_sign": "✘", "na": "N/A"}
MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
          "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def call(action, **data):
    data.update(action=action, accessCode=ACCESS_CODE)
    reply = requests.post(URL, json=data, timeout=60).json()
    if not reply.get("ok"):
        raise RuntimeError(reply.get("error", "The request failed."))
    return reply


def text(value):
    if value is None or value != value:  # empty cell
        return ""
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    return str(value).strip()


def key(name):
    return " ".join(text(name).lower().split())


def day(value):
    """A date cell as (month, day), whichever way WPS hands it over."""
    if isinstance(value, datetime.date):
        return (value.month, value.day) if value == value else None
    shown = text(value)
    if shown.isdigit():  # spreadsheet date number
        d = datetime.date(1899, 12, 30) + datetime.timedelta(days=int(shown))
        return (d.month, d.day)
    for pattern in ("%d-%b", "%Y-%m-%d", "%Y-%m-%d %H:%M:%S", "%Y/%m/%d"):
        try:
            # 2000 is a leap year, so 29-Feb can be read too.
            if pattern == "%d-%b":
                d = datetime.datetime.strptime(shown + "-2000", "%d-%b-%Y")
            else:
                d = datetime.datetime.strptime(shown, pattern)
            return (d.month, d.day)
        except ValueError:
            pass
    return None


def letter(column):  # 0 is A
    name = ""
    column += 1
    while column:
        column, rest = divmod(column - 1, 26)
        name = chr(65 + rest) + name
    return name


ROWS = 200  # the form list can grow


def read():
    grid = xl(f"A1:AZ{ROWS}", sheet_name=SHEET).values.tolist()
    grid += [[] for _ in range(ROWS - len(grid))]
    return [list(row) + [None] * (52 - len(row)) for row in grid]


def rgb(red, green, blue):
    return red + green * 256 + blue * 65536


# The same colours the sheet already uses.
COLOURS = {"✓": rgb(0, 255, 0), "✗": rgb(255, 0, 0),
           "✘": rgb(51, 102, 255), "N/A": rgb(192, 192, 192)}


def sheet_object():
    """The sheet as an object that can be coloured, or None."""
    for name in ("Application", "app", "wps"):
        try:
            found = eval(name)
            try:
                return found.Sheets(SHEET)
            except Exception:
                return found.Worksheets.Item(SHEET)
        except Exception:
            pass
    return None


def paint(column, first_row):
    """Colours every mark in the column to match its symbol, replacing a wrong
    colour. A hand-written "×" is left alone, as it may be red or blue."""
    grid = read()
    sheet = sheet_object()
    try:
        if sheet is None:
            raise RuntimeError("no sheet object")
        for r in range(first_row, ROWS):
            colour = COLOURS.get(text(grid[r][column]))
            if colour is None:
                continue
            inside = sheet.Range(f"{letter(column)}{r + 1}").Interior
            inside.Color = colour
            if int(inside.Color) != colour:
                raise RuntimeError("the colour did not stay")
        return True
    except Exception as error:
        print(f"Colours NOT set ({error}). Send this line: {GIVEN}")
        return False


def repaint():
    """Puts the colours right in columns written by CareTick earlier."""
    grid = read()
    head = next((r for r in range(58) if key(grid[r][1]) == "name of documents"), None)
    if head is None:
        return
    for column in range(2, 52):
        marks = {text(grid[r][column]) for r in range(head + 2, ROWS)}
        # Only CareTick writes these two crosses.
        if marks & {"✗", "✘"} and not paint(column, head + 2):
            return


def fill(entry):
    grid = read()
    head = next((r for r in range(58) if key(grid[r][1]) == "name of documents"), None)
    if head is None:
        raise RuntimeError('"Name of documents" was not found in column B.')
    rows = {key(grid[r][1]): r for r in range(head + 2, ROWS) if key(grid[r][1])}

    date = datetime.date.fromisoformat(entry["date"])
    wanted = (date.month, date.day)
    # This room and date if it is there already, else the first empty column.
    column = next((c for c in range(2, 52)
                   if text(grid[head][c]) == entry["room"]
                   and day(grid[head + 1][c]) == wanted), None)
    if column is None:
        column = next((c for c in range(2, 52)
                       if not text(grid[head][c]) and not text(grid[head + 1][c])), None)
    if column is None:
        raise RuntimeError("There is no empty column left.")

    # A form the sheet does not have yet gets a new row under the last one.
    last = max(rows.values()) if rows else head + 1
    for m in entry["rows"]:
        if key(m["name"]) in rows:
            continue
        number = text(grid[last][0])
        last += 1
        rows[key(m["name"])] = last
        write_xl([[m["name"]]], f"B{last + 1}", sheet_name=SHEET)
        if number.isdigit():
            write_xl([[int(number) + 1]], f"A{last + 1}", sheet_name=SHEET)
            grid[last][0] = int(number) + 1

    # Only cells that really change are written. A form that was not sent, or
    # was sent only to "keep", never replaces what the cell already holds.
    old = {r: text(grid[r][column]) for r in rows.values()}
    marks = {r: "N/A" for r in rows.values() if not old[r]}
    for m in entry["rows"]:
        r = rows[key(m["name"])]
        if not (m.get("keep") and old[r]):
            marks[r] = MARKS[m["status"]]
    marks = {r: mark for r, mark in marks.items() if mark != old[r]}
    col = letter(column)
    if not text(grid[head][column]):
        room = int(entry["room"]) if entry["room"].isdigit() else entry["room"]
        write_xl([[room]], f"{col}{head + 1}", sheet_name=SHEET)
        write_xl([[f"{date.day}-{MONTHS[date.month - 1]}"]], f"{col}{head + 2}", sheet_name=SHEET)
    for r, mark in sorted(marks.items()):
        write_xl([[mark]], f"{col}{r + 1}", sheet_name=SHEET)

    # Only report success after reading the marks back.
    after = read()
    if any(text(after[r][column]) != mark for r, mark in marks.items()):
        raise RuntimeError(f"Column {col} does not show the marks. Please check it.")
    paint(column, head + 2)
    return col, len(marks)


def run_once():
    """Writes everything waiting. Returns how many files were found."""
    entries = call("pull")["entries"]
    for entry in entries:
        try:
            col, changed = fill(entry)
            call("done", entries=[{"key": entry["key"], "stamp": entry["stamp"]}])
            print(f"Room {entry['room']} ({entry['date']}): column {col}, {changed} cells changed.")
        except Exception as error:
            print(f"Room {entry['room']} ({entry['date']}): NOT written. {error}")
    return len(entries)


# Click Run once: it keeps looking for new files from the phone for this long.
# Set to 0 to write what is waiting and stop.
WATCH_MINUTES = 60
EVERY_SECONDS = 20

repaint()
if not run_once():
    print("Nothing new from CareTick.")
end = time.time() + WATCH_MINUTES * 60
while time.time() < end:
    time.sleep(EVERY_SECONDS)
    try:
        run_once()
    except Exception as error:  # no internet for a moment: try again
        print(f"Could not check: {error}")
