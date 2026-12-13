import Base
import ./ytmusic.bend as Music

type TimedWord is Data:
  TimedWord{start_ms: U32, end_ms: U32, text: String}

type LineText is Data:
  LineText{text: String}
  WordText{words: List<&2, TimedWord>}

type Line is Data:
  Line{at_ms: U32, content: LineText}

type Song is Data:
  Song{synced: List<&2, Line>, plain: List<&2, String>}

type State is Data:
  State{on: Bool, track: Maybe<&2, Music.TrackId>, song: Maybe<&2, Song>, reply: Maybe<&2, Chan(Maybe<&2, Song>)>}

def initial() -> State:
  State{False{}, None{}, None{}, None{}}

type Digits is Data:
  Digits{value: U32, tail: String}

def head_digit(text: String) -> Bool:
  match text:
    case SCon{c, _}:
      U32.is_lt(U32.sub(Char.to_u32(c), 48), 10)
    case _:
      False{}

def digits(left: Nat, value: U32, text: String, ok: Bool) -> Maybe<&2, Digits>:
  match left text ok:
    case 0n _ _:
      Some{Digits{value, text}}
    case 1n+more SCon{c, +rest} True{}:
      digit = U32.sub(Char.to_u32(c), 48)
      digits(more, (value * 10 + digit : U32), rest, head_digit(rest))
    case _ _ _:
      None{}

def fraction(text: String, place: U32, at_ms: U32, ok: Bool) -> Maybe<&2, Line>:
  match text place ok:
    case SCon{']', _} 100 _:
      None{}
    case SCon{']', rest} _ _:
      Some{Line{at_ms, LineText{String.trim(rest)}}}
    case _ 0 _:
      None{}
    case SCon{c, +rest} +scale True{}:
      digit = U32.sub(Char.to_u32(c), 48)
      fraction(rest, U32.div(scale, 10), (at_ms + digit * scale : U32), head_digit(rest))
    case _ _ _:
      None{}

def stamp_tail(tail: String, at_ms: U32) -> Maybe<&2, Line>:
  match tail:
    case SCon{']', text}:
      Some{Line{at_ms, LineText{String.trim(text)}}}
    case SCon{'.', +rest}:
      fraction(rest, 100, at_ms, head_digit(rest))
    case _:
      None{}

def stamp_seconds(ok: Bool, minutes: U32, seconds: U32, tail: String) -> Maybe<&2, Line>:
  match ok:
    case True{}:
      stamp_tail(tail, ((minutes * 60 + seconds) * 1000 : U32))
    case False{}:
      None{}

def stamp_time(parsed: Maybe<&2, Digits>, minutes: U32) -> Maybe<&2, Line>:
  match parsed:
    case Some{Digits{+seconds, tail}}:
      stamp_seconds(U32.is_lt(seconds, 60), minutes, seconds, tail)
    case None{}:
      None{}

def stamp_minutes(parsed: Maybe<&2, Digits>) -> Maybe<&2, Line>:
  match parsed:
    case Some{Digits{minutes, SCon{':', +rest}}}:
      stamp_time(digits(2n, 0, rest, head_digit(rest)), minutes)
    case _:
      None{}

def parse_line(raw: String) -> Maybe<&2, Line>:
  match raw:
    case SCon{'[', +rest}:
      stamp_minutes(digits(2n, 0, rest, head_digit(rest)))
    case _:
      None{}

def parse_lines(lines: List<&2, String>, line: Maybe<&2, Line>) -> List<&2, Line>:
  match lines line:
    case Nil{} Some{item}:
      [item]
    case Nil{} None{}:
      []
    case head <> tail Some{item}:
      item <> parse_lines(tail, parse_line(head))
    case head <> tail None{}:
      parse_lines(tail, parse_line(head))

def parse_synced(text: String) -> List<&2, Line>:
  parse_lines(String.lines(text), None{})

def plain_or_empty(+text: String, empty: Bool) -> List<&2, String>:
  match empty:
    case True{}:
      []
    case False{}:
      String.lines(String.trim(text))

def plain_lines(+text: String) -> List<&2, String>:
  plain_or_empty(text, String.is_empty(String.trim(text)))

def song_of(synced_text: String, plain_text: String) -> Song:
  Song{parse_synced(synced_text), plain_lines(plain_text)}

def next_at(+lines: List<&2, Line>) -> U32:
  match lines:
    case Line{at_ms, _} <> _:
      at_ms
    case Nil{}:
      0

def active_loop(+lines: List<&2, Line>, +position_ms: U32, +index: Nat, +active: Nat, le: Bool) -> Nat:
  match lines le:
    case Nil{} _:
      active
    case _ False{}:
      active
    case Line{_, _} <> rest True{}:
      active_loop(rest, position_ms, 1n+index, index, U32.is_le(next_at(rest), position_ms))

def active_at(+lines: List<&2, Line>, +position_ms: U32) -> Nat:
  active_loop(lines, position_ms, 0n, 0n, U32.is_le(next_at(lines), position_ms))

def words_text(words: List<&2, TimedWord>) -> String:
  match words:
    case Nil{}:
      ""
    case TimedWord{_, _, text} <> rest:
      text ++ words_text(rest)

def active_word_loop(words: List<&2, TimedWord>, +position: U32, +index: Nat, +active: Maybe<&2, Nat>) -> Maybe<&2, Nat>:
  match words:
    case Nil{}:
      active
    case TimedWord{start, end, _} <> rest:
      within = U32.is_le(start, position) && U32.is_lt(position, end)
      active_word_loop(rest, position, 1n+index, Bool.pick(Maybe<&2, Nat>, within, Some{index}, active))

def active_word(words: List<&2, TimedWord>, position: U32) -> Maybe<&2, Nat>:
  active_word_loop(words, position, 0n, None{})

def plain_active(+total_lines: Nat, position_ms: U32, total_ms: U32) -> Nat:
  match total_ms:
    case 0:
      0n
    case _:
      Nat.min(Nat.sub(total_lines, 1n), Nat.div(Nat.mul(U32.to_nat(position_ms), total_lines), U32.to_nat(total_ms)))

def hex_digit(+value: U32) -> Char:
  Char.from_u32(Bool.pick(U32, U32.is_lt(value, 10), U32.add(value, 48), U32.add(value, 87)))

def percent_byte(+byte: U32) -> String:
  "%" ++ SCon{hex_digit(U32.div(byte, 16)), SCon{hex_digit(U32.mod(byte, 16)), ""}}

def encode_from_three(+code: U32, three: Bool) -> String:
  match three:
    case True{}:
      percent_byte(U32.add(224, U32.div(code, 4096))) ++
        percent_byte(U32.add(128, U32.mod(U32.div(code, 64), 64))) ++
        percent_byte(U32.add(128, U32.mod(code, 64)))
    case False{}:
      percent_byte(U32.add(240, U32.div(code, 262144))) ++
        percent_byte(U32.add(128, U32.mod(U32.div(code, 4096), 64))) ++
        percent_byte(U32.add(128, U32.mod(U32.div(code, 64), 64))) ++
        percent_byte(U32.add(128, U32.mod(code, 64)))

def encode_from_two(+code: U32, two: Bool) -> String:
  match two:
    case True{}:
      percent_byte(U32.add(192, U32.div(code, 64))) ++
        percent_byte(U32.add(128, U32.mod(code, 64)))
    case False{}:
      encode_from_three(code, U32.is_lt(code, 65536))

def encode_from(+code: U32, ascii: Bool) -> String:
  match ascii:
    case True{}:
      percent_byte(code)
    case False{}:
      encode_from_two(code, U32.is_lt(code, 2048))

def is_unreserved(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '-') || Char.is_eq(c, '_') ||
    Char.is_eq(c, '.') || Char.is_eq(c, '~')

def encode_checked(c: Char, unreserved: Bool, +code: U32) -> String:
  match unreserved:
    case True{}:
      SCon{c, ""}
    case False{}:
      encode_from(code, U32.is_lt(code, 128))

def encode_char(+c: Char) -> String:
  encode_checked(c, is_unreserved(c), Char.to_u32(c))

def encode_text(text: String, +acc: String) -> String:
  match text:
    case SNil{}:
      acc
    case SCon{c, rest}:
      encode_text(rest, acc ++ encode_char(c))

def percent_encode(+text: String) -> String:
  encode_text(text, "")
