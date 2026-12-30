"""Build an editor family from Monaspace Krypton's two heaviest faces.

The editor uses weight 400 for normal text and 700 for bold tokens. Preserve
the outlines and remap those requests to the original 700 and 800 faces.
"""
import argparse
from pathlib import Path

from fontTools.ttLib import TTFont

FAMILY = "RSCode Editor Mono"
POSTSCRIPT = "RSCodeEditorMono"
SOURCE_FACES = {
    "MonaspaceKrypton-Bold", "MonaspaceKrypton-BoldItalic",
    "MonaspaceKrypton-ExtraBold", "MonaspaceKrypton-ExtraBoldItalic",
}


def remap(source: Path, destination: Path) -> str | None:
    with TTFont(source, recalcTimestamp=False) as font:
        names = font["name"]
        family_names = [names.getDebugName(i) or "" for i in (1, 16)]
        if not any("Krypton" in name for name in family_names):
            return None
        os2 = font["OS/2"]
        if os2.usWeightClass not in (700, 800):
            return None
        if "fvar" in font:
            raise ValueError(f"Expected a static font: {source}")

        bold = os2.usWeightClass == 800
        italic = bool(os2.fsSelection & 1 or font["head"].macStyle & 2)
        style = ("Bold Italic" if italic else "Bold") if bold else ("Italic" if italic else "Regular")
        slug = style.lower().replace(" ", "")
        postscript = f"{POSTSCRIPT}-{style.replace(' ', '')}"
        values = {
            1: FAMILY, 2: style, 3: postscript, 4: f"{FAMILY} {style}",
            6: postscript, 16: FAMILY, 17: style, 18: f"{FAMILY} {style}",
            21: FAMILY, 22: style,
        }
        for name_id in (*values, 20, 25):
            names.removeNames(nameID=name_id)
        for name_id, value in values.items():
            names.setName(value, name_id, 3, 1, 0x409)
            names.setName(value, name_id, 1, 0, 0)

        os2.usWeightClass = 700 if bold else 400
        os2.fsSelection &= ~((1 << 5) | (1 << 6))
        if bold:
            os2.fsSelection |= 1 << 5
        elif not italic:
            os2.fsSelection |= 1 << 6
        font["head"].macStyle = (font["head"].macStyle & ~3) | int(bold) | (int(italic) << 1)
        os2.fsSelection = (os2.fsSelection & ~1) | int(italic)
        if "CFF " in font:
            cff = font["CFF "].cff
            cff.fontNames = [postscript]
            top = cff.topDictIndex[0]
            top.FamilyName = FAMILY
            top.FullName = f"{FAMILY} {style}"
            top.Weight = "Bold" if bold else "Regular"
        for table in ("STAT", "DSIG"):
            if table in font:
                del font[table]

        target = destination / f"{slug}{source.suffix.lower()}"
        if target.exists():
            raise ValueError(f"Duplicate font face: {target}")
        font.save(target)
        return slug


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    faces = set()
    for source in sorted(args.source.rglob("*")):
        if source.stem in SOURCE_FACES and source.suffix.lower() in (".otf", ".ttf"):
            face = remap(source, args.destination)
            if face:
                faces.add(face)
    if faces != {"regular", "italic", "bold", "bolditalic"}:
        raise ValueError(f"Unexpected font faces: {sorted(faces)}")


if __name__ == "__main__":
    main()
