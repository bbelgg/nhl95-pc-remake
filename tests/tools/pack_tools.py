#!/usr/bin/env python3
"""The tools for roster packs, on an invented pack: python3 tests/tools/pack_tools.py (a part of tools/check.sh). Needs neither the game's files nor the web."""
import contextlib, io, json, runpy, shutil, struct, sys, tempfile, unittest, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
tool = lambda name: runpy.run_path(str(ROOT / "tools" / name), run_name="x")
COLORS, PACKS, RECENT = tool("team-colors.py"), tool("roster-pack.py"), tool("recent-season.py")
KIT = {"stripe": "BAND", "pads": "RAILS", "leather": "ece7dc", "home": ["f8fafc"] * 8, "road": ["23252c"] * 8}
MEN = [("Ann", "First", "C", 0, 9), ("Bo", "Second", "G", 25, 1), ("Cy", "Third", "G", 26, 30)]


def pack(at):
    """Two teams of a skater and two goalies each. The second team is one of the original's, so it has no colours of its own."""
    teams, keys, att = bytearray(), bytearray(), bytearray()
    for code in ("AAA", "BBB"):
        record, slots = bytearray(0x2e8), [-1] * 28
        record[0:3] = code.encode()
        for first, last, pos, slot, number in MEN:
            slots[slot] = len(keys)
            man = bytearray(0x34)
            man[1], man[2] = number, ord(pos)
            man[3:3 + len(first)], man[0x13:0x13 + len(last)] = first.encode(), last.encode()
            struct.pack_into("<3i", man, 0x24, len(att), len(att) * 3, 0)
            keys += man
            att += bytes([0] + [5 + slot % 25 * 10] * 7 + [3] + [0] * 11)
        struct.pack_into("<28i", record, 0x4c, *slots)
        record[0xbc + 36:0xbc + 38] = bytes([25, 26])
        teams += record
    for name, data in (("teams.db", teams), ("key.db", keys), ("att.db", att), ("career.db", bytes(len(att) * 3 + 60)), ("season.db", b"0")):
        (at / name).write_bytes(data)
    for name in COLORS["SIDES"].values():
        (at / name).write_bytes(bytes(range(256)) + bytes(0x1c0 - 256))
    info = {"id": "try", "name": "Try", "version": 1, "tag": "TRY", "set": 9, "teams": [{"code": "AAA"}, {"code": "BBB", "original": "BBB"}], "kits": {"AAA": KIT}}
    info["files"] = PACKS["sums"](at)
    (at / "pack.json").write_text(PACKS["text"](info))
    return at


class Tools(unittest.TestCase):
    def setUp(self):
        self.place = tempfile.TemporaryDirectory()
        self.pack = pack(Path(self.place.name))
        self.read = lambda: json.loads((self.pack / "pack.json").read_text())

    def tearDown(self):
        self.place.cleanup()

    def test_color_of_one_part(self):
        before = (self.pack / "awaypals.bin").read_bytes()
        self.assertEqual(COLORS["change"](self.pack, {"AAA": {"home": {"helmet": "navy"}}}), ["AAA"])
        info = self.read()
        self.assertEqual(info["kits"]["AAA"]["home"], ["f8fafc"] * 5 + ["132953"] + ["f8fafc"] * 2)
        self.assertEqual((info["version"], info["files"]), (2, PACKS["sums"](self.pack)))
        home = (self.pack / "homepals.bin").read_bytes()
        self.assertEqual(home[(0xbf - 0x90) * 3:(0xbf - 0x90) * 3 + 3], bytes([5, 10, 20]))     # the classic helmet too
        self.assertEqual(home[0xc0 + 0xc5:0xc0 + 0xca], before[0xc0 + 0xc5:0xc0 + 0xca])        # the club's classic crest stays
        self.assertEqual(COLORS["change"](self.pack, {"AAA": {"home": {"helmet": "navy"}}}), [])
        self.assertEqual(self.read()["version"], 2)

    def test_mistakes_change_nothing(self):
        before = {p.name: p.read_bytes() for p in self.pack.iterdir()}
        with self.assertRaises(SystemExit) as said:
            COLORS["change"](self.pack, {"AAA": {"home": {"helmet": "navy", "hat": "red"}, "stripe": "WAVY", "road": ["red"] * 7}, "ZZZ": {}})
        for word in ("hat", "WAVY", "7 colors", "ZZZ"):
            self.assertIn(word, str(said.exception))
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.pack.iterdir()})

    def test_readable_files(self):
        """A pack of `format` 2 goes into the zip as it is, once the game has read it. (Here without the game.)"""
        folder, out = self.pack / "harbor_league", self.pack / "out.zip"
        shutil.copytree(ROOT / "maker/sample/harbor_league", folder)
        (folder / "logos/NONE.svg").write_text("<svg/>")
        asked, inside = [], PACKS["main"].__globals__
        before, inside["game_checks"] = inside["game_checks"], lambda at: asked.append(at.name) or len(asked) < 3
        try:
            with contextlib.redirect_stdout(io.StringIO()) as said:
                PACKS["main"](["zip", str(folder), str(out)])
                with self.assertRaises(SystemExit) as done:
                    PACKS["main"](["check", str(folder)])
                self.assertEqual(done.exception.code, 0)
                with self.assertRaises(SystemExit) as done:
                    PACKS["main"](["check", str(folder)])
                self.assertEqual(done.exception.code, 1)
                with self.assertRaises(SystemExit):
                    PACKS["main"](["sum", str(folder)])
        finally:
            inside["game_checks"] = before
        self.assertIn("nothing to sum up", said.getvalue())
        names = zipfile.ZipFile(out).namelist()
        self.assertEqual(names[:4], ["harbor_league/" + n for n in ("pack.json", "teams.json", "players.csv", "lines.csv")])
        self.assertEqual(sorted(names[4:]), [f"harbor_league/logos/{c}.svg" for c in ("ANC", "BRK", "FOX", "OWL", "PIK", "STM")])
        self.assertEqual(zipfile.ZipFile(out).read(names[0]), (folder / "pack.json").read_bytes())

    def test_a_team_without_colors(self):
        with self.assertRaises(SystemExit):
            COLORS["change"](self.pack, {"BBB": {"home": {"helmet": "red"}}})
        self.assertEqual(COLORS["change"](self.pack, {"BBB": {"home": ["red"] * 8, "away": ["white"] * 8}}), ["BBB"])
        self.assertEqual(len((self.pack / "homepals.bin").read_bytes()), 0x1c0)

    def test_report(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            PACKS["report"](self.pack)
        said = out.getvalue()
        for line in ("logos       missing: AAA\n", "colors      all", "statistics  0 of 6 men", "faces       0 of 2 skaters", "masks       0 of 4 goalies", "AAA Bo Second starts, Cy Third is rated higher"):
            self.assertIn(line, said)

    def test_contents(self):
        for kind, name, row in (("faces", "ann first", {"photo": "a.png"}), ("masks", "bo second (bbb)", {"file": "b.png"}), ("masks", "cy third", {"shell": "#fff"}), ("masks", "cy third (aaa)", {"shape": "helmet"})):
            (self.pack / kind).mkdir(exist_ok=True)
            book = self.pack / kind / f"{kind}.json"
            rows = json.loads(book.read_text())[kind] if book.exists() else {}
            book.write_text(json.dumps({"version": 1, kind: {**rows, name: row}}))
        (self.pack / "logos").mkdir()
        (self.pack / "logos/TRY-AAA-dark.png").write_bytes(b"")
        info = PACKS["seal"](self.pack, self.read())
        self.assertEqual(info["contents"], {"logos": [2, 2], "jerseys": [2, 2], "statistics": [0, 6], "faces": [2, 2], "masks": [2, 4]})
        self.assertTrue(PACKS["fits"](self.pack, info))
        self.assertEqual(PACKS["contents"](self.pack, info, None, False)["faces"], [0, 2])
        (self.pack / "logos/TRY-AAA-dark.png").unlink()
        self.assertFalse(PACKS["fits"](self.pack, info))

    def test_club_page(self):
        row = RECENT["cells"]('\n| style="text-align:left;"|{{sortname|José|Ünal}} || 12 || 1,204:30 || −3')
        self.assertEqual(row, ["José Ünal", "12", "1,204:30", "-3"])
        self.assertEqual([RECENT["count"](x) for x in row[1:]], [12, 1204, -3])
        self.assertEqual((RECENT["plain"]("Søren Ünal"), RECENT["bare"]("Søren Ünal")), ("sorenunal", "srennal"))

    def test_same_men(self):
        man = lambda name, kind, no, **x: dict(name=name, kind=kind, no=no, **x)
        known = [man("Al Same", "F", 9, r=1, card=1), man("Al Same", "F", 8, r=2, card=2), man("Bé One", "D", 4, r=3, card=3)]
        found = RECENT["same"](known, [man("Al Same", "F", 8), man("Al Same", "F", 7), man("Be One", "D", 5), man("Be One", "F", 4)])
        self.assertEqual([(p["name"], p["r"]) for p in found], [("Al Same", 2), ("Be One", 3)])


if __name__ == "__main__":
    unittest.main()
