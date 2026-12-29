"""فهم جملة الطلبات."""
import unittest

from groceries import parse


class ParserTest(unittest.TestCase):
    def one(self, t):
        r = parse(t)
        self.assertEqual(len(r), 1, r)
        return r[0]

    def test_sentence(self):
        r = parse("جبت ٢ كيلو طماطم ب 40 وفرختين ولبن و3 كيس مكرونة ب٦٠ جنيه")
        got = [(i["name"], i["qty"], i["unit"], i["place"], i["price"]) for i in r]
        self.assertEqual(got, [("طماطم", 2, "كيلو", "fridge", 40), ("فراخ", 2, "حبة", "freezer", 0),
                               ("لبن", 1, "حبة", "fridge", 0), ("مكرونة", 3, "كيس", "pantry", 60)])

    def test_words(self):
        r = self.one("نص كيلو جبنة رومي")
        self.assertEqual((r["name"], r["qty"], r["unit"]), ("جبنة رومي", .5, "كيلو"))
        self.assertEqual(self.one("علبتين تونة")["qty"], 2)
        self.assertEqual(self.one("صلصة طماطم")["place"], "pantry")
        self.assertEqual(self.one("ورق عنب")["name"], "ورق عنب")  # الواو مش عطف
        self.assertEqual(self.one("2كيلو بطاطس")["unit"], "كيلو")
        self.assertEqual(parse("  "), [])


if __name__ == "__main__":
    unittest.main()
