import Base
import ./frame.bend as Frame
import ./graphics.bend as Graphics
import ./layout.bend as Layout
import ./terminal.bend as Terminal
import ./ytmusic.bend as Music

type Slot is Data:
  Slot{row: Nat, column: Nat, cols: Nat, rows: Nat, under_border: Bool}

# Keep the column's full width, with room below for selection metadata.
# A roughly square box assumes cells are about twice as tall as they are wide.
def slot(layout: Layout.Frame) -> Slot:
  match layout:
    case Layout.Frame{_, _, Layout.Columns{left, list, +cols}, Layout.Rows{top, body, _}}:
      Slot{1n+top, 1n+Nat.add(left, list), cols, Nat.min(Nat.sub(body, 5n), Nat.div(1n+cols, 2n)), False{}}

def placeholder(center: Bool, +width: Nat, background: String) -> String:
  match width:
    case 0n:
      ""
    case _:
      +icon = Bool.pick(String, center, String.repeat(" ", Nat.div(Nat.sub(width, 1n), 2n)) ++ "◎", "")
      background ++ Terminal.csi("90m") ++ Frame.fit(width, icon) ++ Terminal.csi("0m")

type Pixels is Data:
  Pixels{width: Nat, height: Nat}

type Probe is Data:
  Probe{kitty: Bool, sixel: Bool, colors: U32, pixels: Maybe<&2, Pixels>}

def record(probe: Probe, reply: Graphics.Reply) -> Probe:
  match probe reply:
    case Probe{_, sixel, colors, pixels} Graphics.KittySupported{}:
      Probe{True{}, sixel, colors, pixels}
    case Probe{kitty, _, colors, pixels} Graphics.SixelSupported{}:
      Probe{kitty, True{}, colors, pixels}
    case Probe{kitty, sixel, _, pixels} Graphics.SixelPalette{colors}:
      Probe{kitty, sixel, colors, pixels}
    case Probe{kitty, sixel, colors, _} Graphics.CellPixels{width, height}:
      Probe{kitty, sixel, colors, Some{Pixels{width, height}}}

def fresh(probe: Probe) -> Probe:
  match probe:
    case Probe{kitty, sixel, colors, _}:
      Probe{kitty, sixel, colors, None{}}

type Source is Data:
  Source{track: String, url: String}

def same_source(a: Source, b: Source) -> Bool:
  match a b:
    case Source{id0, url0} Source{id1, url1}:
      String.eq(id0, id1) && String.eq(url0, url1)

type Spec is Data:
  Spec{source: Source, kitty_id: U32, width: U32, height: U32, cols: Nat, rows: Nat, colors: U32, inset: U32}

def request(probe: Probe, id: U32, place: Slot, source: Maybe<&2, Source>) -> Maybe<&2, Spec>:
  match probe place source:
    case Probe{+kitty, sixel, colors, Some{Pixels{w, +h}}} Slot{_, _, +cols, +rows, bordered} Some{source}:
      +width = (U32.from_nat(w) * U32.from_nat(cols) : U32)
      +height = (U32.from_nat(h) * U32.from_nat(rows) : U32)
      inset = Bool.pick(U32, bordered, U32.from_nat(Nat.div(4n+h, 8n)), 0)
      Bool.pick(Maybe<&2, Spec>, (kitty || sixel) && U32.is_gt(width, 0) && U32.is_gt(height, 0), Some{Spec{source, Bool.pick(U32, kitty, id, 0), width, height, cols, rows, Bool.pick(U32, kitty, 0, colors), inset}}, None{})
    case _ _ _:
      None{}

def same_spec(a: Spec, b: Spec) -> Bool:
  match a b:
    case Spec{u0, k0, w0, h0, c0, r0, p0, i0} Spec{u1, k1, w1, h1, c1, r1, p1, i1}:
      same_source(u0, u1) && U32.is_eq(k0, k1) && U32.is_eq(w0, w1) && U32.is_eq(h0, h1) && Nat.is_eq(c0, c1) && Nat.is_eq(r0, r1) && U32.is_eq(p0, p1) && U32.is_eq(i0, i1)

type Rendered is Data:
  Rendered{spec: Spec, pixels: String}

type Placed is Data:
  Placed{slot: Slot, spec: Spec}

type Box is Data:
  Box{slot: Slot, source: Maybe<&2, Source>, lookup: String}

def entity_box(slot: Slot, id: String, cover: Maybe<&2, String>) -> Box:
  match cover:
    case Some{url}:
      Box{slot, Some{Source{id, url}}, ""}
    case None{}:
      Box{slot, None{}, ""}

def song_box(slot: Slot, track: Maybe<&2, Music.Track>, lookup: Bool) -> Box:
  match track:
    case Some{Music.Track{Music.TrackId{id}, title, artist, None{}, _, _}}:
      Box{slot, Some{Source{id, ""}}, Bool.pick(String, lookup, title ++ " " ++ artist, "")}
    case Some{Music.Track{Music.TrackId{id}, _, _, Some{url}, _, _}}:
      Box{slot, Some{Source{id, url}}, ""}
    case None{}:
      Box{slot, None{}, ""}

def erase_lines(rows: Nat, +row: Nat, +column: Nat, +erase: String) -> String:
  match rows:
    case 0n:
      ""
    case 1n+rest:
      Graphics.cursor(row, column) ++ erase ++ erase_lines(rest, 1n+row, column, erase)

def restore_border(bordered: Bool, y: Nat, x: Nat, cols: Nat) -> String:
  match bordered:
    case True{}:
      Graphics.cursor(y, x) ++ Frame.separator(cols)
    case False{}:
      ""

def remove(old: Maybe<&2, Placed>, resized: Bool) -> String:
  match old resized:
    case Some{Placed{Slot{+y, +x, +cols, rows, bordered}, Spec{_, 0, _, _, _, _, _, _}}} False{}:
      Terminal.csi("0m") ++ erase_lines(rows, y, x, Terminal.csi(Nat.show(cols) ++ "X")) ++ restore_border(bordered, y, x, cols)
    case Some{Placed{_, Spec{_, 0, _, _, _, _, _, _}}} _:
      ""
    case Some{Placed{_, Spec{_, id, _, _, _, _, _, _}}} _:
      Graphics.delete_kitty(id)
    case _ _:
      ""

def same_place(before: Maybe<&2, Placed>, place: Placed) -> Bool:
  match before place:
    case Some{Placed{Slot{y0, x0, _, _, _}, a}} Placed{Slot{y1, x1, _, _, _}, b}:
      Nat.is_eq(y0, y1) && Nat.is_eq(x0, x1) && same_spec(a, b)
    case _ _:
      False{}

type Overlay is Data:
  Overlay{shown: Maybe<&2, Placed>, before: String, after: String}

def replace_image(matches: Bool, old: Maybe<&2, Placed>, +next: Placed, pixels: String) -> Overlay:
  match matches next:
    case True{} Placed{Slot{y, x, _, _, _}, _}:
      Overlay{Some{next}, remove(old, False{}), Graphics.cursor(y, x) ++ pixels}
    case False{} _:
      Overlay{None{}, remove(old, False{}), ""}

def place_image(same: Bool, old: Maybe<&2, Placed>, +next: Placed, result: Maybe<&2, Rendered>) -> Overlay:
  match same next result:
    case True{} _ _:
      Overlay{Some{next}, "", ""}
    case False{} Placed{_, +want} Some{Rendered{have, pixels}}:
      replace_image(same_spec(have, want), old, next, pixels)
    case _ _ _:
      Overlay{None{}, remove(old, False{}), ""}

def overlay(+old: Maybe<&2, Placed>, +slot: Slot, wanted: Maybe<&2, Spec>, result: Maybe<&2, Rendered>) -> Overlay:
  match wanted:
    case Some{+spec}:
      place_image(same_place(old, Placed{slot, spec}), old, Placed{slot, spec}, result)
    case None{}:
      Overlay{None{}, remove(old, False{}), ""}

