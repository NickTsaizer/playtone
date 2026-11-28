import Base
import ../src/artwork.bend as Art
import ../src/graphics.bend as Graphics
import ../src/ytmusic.bend as Music

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def spec(id: String) -> Art.Spec:
  Art.Spec{Art.Source{id, ""}, 1000, 280, 280, 28n, 14n, 0, 0}

def lookup_is(box: Art.Box, url: String, lookup: String) -> Bool:
  match box:
    case Art.Box{_, Some{Art.Source{"ABCDEFGHIJK", source}}, query}:
      String.eq(source, url) && String.eq(query, lookup)
    case _:
      False{}

def drawn(overlay: Art.Overlay, text: String) -> Bool:
  match overlay:
    case Art.Overlay{Some{_}, "", draw}:
      String.eq(draw, text)
    case _:
      False{}

def erased(overlay: Art.Overlay, text: String) -> Bool:
  match overlay:
    case Art.Overlay{None{}, erase, ""}:
      String.eq(erase, text)
    case _:
      False{}

def main() -> IO(Unit):
  do IO<Unit>:
    +slot : Art.Slot = Art.Slot{2n, 79n, 28n, 14n, False{}}
    +missing : Music.Track = Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Song", "Author", None{}, None{}, None{}}
    +known : Music.Track = Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Song", "Author", Some{"https://example.org/art"}, None{}, None{}}
    expect(lookup_is(Art.song_box(slot, Some{missing}, True{}), "", "Song Author"), "A playlist track without a URL cannot look up its cover.")
    expect(lookup_is(Art.song_box(slot, Some{missing}, False{}), "", ""), "An offline History selection tried to look up its cover.")
    expect(lookup_is(Art.song_box(slot, Some{known}, True{}), "https://example.org/art", ""), "A known cover also requested a lookup.")

    +wanted : Art.Spec = spec("ABCDEFGHIJK")
    +other : Art.Spec = spec("LMNOPQRSTUV")
    +shown : Maybe<&2, Art.Placed> = Some{Art.Placed{slot, wanted}}
    expect(drawn(Art.overlay(None{}, slot, Some{wanted}, Some{Art.Rendered{wanted, "pixels"}}), Graphics.cursor(2n, 79n) ++ "pixels"), "A fresh cover was not sent to the terminal.")
    expect(drawn(Art.overlay(shown, slot, Some{wanted}, None{}), ""), "An unchanged placement required a retained pixel payload.")
    expect(erased(Art.overlay(shown, slot, Some{other}, Some{Art.Rendered{wanted, "stale"}}), Graphics.delete_kitty(1000)), "A changed selection did not delete the old Kitty image or discard stale pixels.")
    expect(erased(Art.overlay(None{}, slot, Some{wanted}, None{}), ""), "Revisiting a selection reused an old render without a fresh result.")
    IO.print("Artwork placement tests passed.")
