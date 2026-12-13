import Base
import ../src/lyrics.bend as Lyrics

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def stamped(lines: List<&2, Lyrics.Line>) -> Bool:
  match lines:
    case Lyrics.Line{1000, Lyrics.LineText{first}} <> Lyrics.Line{2300, Lyrics.LineText{second}} <> Lyrics.Line{3420, Lyrics.LineText{third}} <> Lyrics.Line{4015, Lyrics.LineText{fourth}} <> Nil{}:
      String.eq(first, "первая") && String.eq(second, "second") && String.eq(third, "third") && String.eq(fourth, "fourth")
    case _:
      False{}

def main() -> IO(Unit):
  do IO<Unit>:
    +lines : List<&2, Lyrics.Line> = Lyrics.parse_synced("[ar:Artist]\n[00:01] первая\r\n[00:02.3] second\n[00:03.42] third\n[00:04.015] fourth\n[00:60.00] ignored\n[00:05.1234] ignored\n[00:06.12 without a bracket\n[00x07] ignored")
    expect(stamped(lines), "LRC timestamps lost precision or malformed lines were accepted.")
    expect(Nat.is_eq(Lyrics.active_at(lines, 3419), 1n), "The next lyric became active too soon.")
    expect(Nat.is_eq(Lyrics.active_at(lines, 3420), 2n), "The active lyric did not advance on its timestamp.")
    expect(String.eq(Lyrics.percent_encode("А & 界 🎵"), "%d0%90%20%26%20%e7%95%8c%20%f0%9f%8e%b5"), "LRCLIB arguments did not preserve escaped UTF-8.")
    IO.print("Lyrics parsing and URL encoding tests passed.")
