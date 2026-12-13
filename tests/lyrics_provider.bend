import Base
import ../src/lyrics.bend as Lyrics
import ../src/infrastructure/lyrics_provider.bend as Provider

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def no_word(item: Maybe<&2, Nat>) -> Bool:
  match item:
    case None{}:
      True{}
    case _:
      False{}

def word_is(item: Maybe<&2, Nat>, index: Nat) -> Bool:
  match item:
    case Some{found}:
      Nat.is_eq(found, index)
    case None{}:
      False{}

def decoded(song: Maybe<&2, Lyrics.Song>) -> Bool:
  match song:
    case Some{Lyrics.Song{Lyrics.Line{900, Lyrics.WordText{+words}} <> Lyrics.Line{2900, Lyrics.LineText{line}} <> Nil{}, _}}:
      String.eq(Lyrics.words_text(words), "Привет 世界!") && String.eq(line, "Line without words") &&
        no_word(Lyrics.active_word(words, 899)) && word_is(Lyrics.active_word(words, 900), 0n) &&
        no_word(Lyrics.active_word(words, 1000)) && word_is(Lyrics.active_word(words, 1100), 1n) &&
        word_is(Lyrics.active_word(words, 1199), 1n) && word_is(Lyrics.active_word(words, 1200), 2n) &&
        no_word(Lyrics.active_word(words, 1900))
    case _:
      False{}

def legacy(song: Maybe<&2, Lyrics.Song>) -> Bool:
  match song:
    case Some{Lyrics.Song{Lyrics.Line{1300, Lyrics.LineText{text}} <> Nil{}, _}}:
      String.eq(text, "Legacy")
    case _:
      False{}

def main() -> IO(Unit):
  do IO<Unit>:
    timed : Maybe<&2, Lyrics.Song> <- Provider.song_of_body("{\"lyricsfile\":\"version: '1.0'\\nmetadata: {offset_ms: -100}\\nlines:\\n- text: ignored\\n  start_ms: 1000\\n  end_ms: 2000\\n  words:\\n  - {text: 'Привет ', start_ms: 1000, end_ms: 1100}\\n  - {text: 世界, start_ms: 1200}\\n  - {text: '!', start_ms: 1300}\\n- text: Line without words\\n  start_ms: 3000\",\"syncedLyrics\":\"[00:01.3] Legacy\"}")
    expect(decoded(timed), "Lyricsfile did not preserve word text, offset, gaps, or optional end times.")
    old : Maybe<&2, Lyrics.Song> <- Provider.song_of_body("{\"lyricsfile\":\"version: '1.0'\\nlines: [{text: Legacy, start_ms: 1300}]\",\"syncedLyrics\":\"[00:01.3] Legacy\"}")
    expect(legacy(old), "Line-only Lyricsfile did not retain line-level sync.")
    invalid : Maybe<&2, Lyrics.Song> <- Provider.song_of_body("{\"lyricsfile\":\"lines: [[\",\"syncedLyrics\":\"[00:01.3] Legacy\"}")
    expect(legacy(invalid), "Invalid Lyricsfile did not retain legacy LRC.")
    IO.print("LRCLIB response and word timing tests passed.")
